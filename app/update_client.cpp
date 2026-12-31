#include "update_client.h"

#include "package_archive.h"
#include "platform/clock.h"

#include <stdio.h>

namespace mh::app {

namespace {

constexpr u16 kOk = 200;
constexpr u16 kPartialContent = 206;
constexpr u16 kForbidden = 403;
constexpr u16 kNotFound = 404;
constexpr u16 kGone = 410;
constexpr u16 kRangeNotSatisfiable = 416;
constexpr u16 kTooManyRequests = 429;
constexpr StringView kFeedType = "application/vnd.github+json";
constexpr StringView kPackageType = "application/octet-stream";

StringView viewOf(const Vector<char>& text)
{
    return StringView(text.data(), text.size());
}

void replaceText(Vector<char>& output, StringView text)
{
    output.clear();
    output.append(text.data(), text.length());
}

UpdateFailure failureOf(net::NetError error)
{
    switch (error) {
    case net::NetError::CertificateExpired:
    case net::NetError::CertificateNotYetValid:
        return UpdateFailure::Clock;
    case net::NetError::CertificateInvalid:
    case net::NetError::CertificateHostnameMismatch:
    case net::NetError::CertificateUntrusted:
        return UpdateFailure::Certificate;
    default:
        return UpdateFailure::Network;
    }
}

UpdateFailure failureOf(u16 status)
{
    if (status == kNotFound || status == kGone)
        return UpdateFailure::Missing;
    if (status == kForbidden || status == kTooManyRequests)
        return UpdateFailure::Busy;
    return UpdateFailure::Network;
}

bool startsAt(StringView contentRange, u64 offset)
{
    char expected[40];
    const int length = snprintf(expected, sizeof(expected), "bytes %llu-", static_cast<unsigned long long>(offset));
    return contentRange.trimmedAsciiWhitespace().substring(0, static_cast<usize>(length)).equalsIgnoringAsciiCase(StringView(expected, static_cast<usize>(length)));
}

}

UpdateClient::UpdateClient(net::NetworkContext& network, UpdateListener& listener)
    : m_network(network)
    , m_listener(listener)
    , m_loader(network, *this)
{
}

UpdateClient::~UpdateClient()
{
    cancel();
}

void UpdateClient::cancel()
{
    cancelTimer();
    stopLoading();
    m_file.close();
    m_phase = UpdatePhase::Idle;
}

void UpdateClient::stopLoading()
{
    m_loading = false;
    m_loader.cancel();
}

void UpdateClient::cancelTimer()
{
    if (m_timer.isValid())
        m_network.loop.cancel(m_timer);
    m_timer = {};
}

void UpdateClient::check(const ReleaseSource& source)
{
    cancel();
    replaceText(m_address, source.feed);
    replaceText(m_packages, source.packages);
    m_attempts = 0;
    m_phase = UpdatePhase::Checking;
    request();
}

void UpdateClient::download(Release&& release, const char* path)
{
    cancel();
    m_release = move(release);
    replaceText(m_address, viewOf(m_release.address));
    replaceText(m_path, StringView::fromCString(path));
    m_path.push('\0');
    m_attempts = 0;
    m_downloadedAnew = false;
    m_phase = UpdatePhase::Downloading;
    if (!openPackage()) {
        fail(UpdateFailure::Storage);
        return;
    }
    const i64 size = m_file.size();
    m_received = size > 0 ? static_cast<u64>(size) : 0;
    if (m_received > m_release.size) {
        m_received = 0;
        if (!m_file.truncate(0)) {
            fail(UpdateFailure::Storage);
            return;
        }
    }
    report(m_phase);
    if (m_received == m_release.size)
        finishPackage();
    else
        request();
}

bool UpdateClient::openPackage()
{
    if (!platform::fileExists(m_path.data()) && !m_file.create(m_path.data()))
        return false;
    return m_file.openForUpdate(m_path.data());
}

void UpdateClient::request()
{
    net::Url url;
    net::HeaderList headers;
    headers.add("Accept", downloads() ? kPackageType : kFeedType);
    if (downloads() && m_received) {
        char range[40];
        const int length = snprintf(range, sizeof(range), "bytes=%llu-", static_cast<unsigned long long>(m_received));
        headers.add("Range", StringView(range, static_cast<usize>(length)));
    }
    net::LoadOptions options;
    options.cacheMode = net::CacheMode::NoStore;
    options.credentials = net::CredentialsMode::Omit;
    options.referrerPolicy = net::ReferrerPolicy::NoReferrer;
    options.headers = &headers;
    m_feed.clear();
    m_attemptStart = m_received;
    m_loading = true;
    if (net::Url::parse(viewOf(m_address), nullptr, url) && m_loader.start(url, options))
        return;
    m_loading = false;
    retryOrFail(UpdateFailure::Network);
}

void UpdateClient::requestAgain(void* self)
{
    UpdateClient& client = *static_cast<UpdateClient*>(self);
    client.m_timer = {};
    client.request();
}

void UpdateClient::retryOrFail(UpdateFailure failure)
{
    if (m_received >= m_attemptStart + kNoticeableProgress)
        m_attempts = 0;
    if (++m_attempts >= (downloads() ? kDownloadAttempts : kCheckAttempts)) {
        fail(failure);
        return;
    }
    const u32 delay = kFirstRetryDelay << (m_attempts - 1);
    m_timer = m_network.loop.schedule(delay < kLongestRetryDelay ? delay : kLongestRetryDelay, &requestAgain, this);
}

void UpdateClient::restartPackage(UpdateFailure failure)
{
    m_received = 0;
    m_attemptStart = 0;
    if (m_file.truncate(0))
        retryOrFail(failure);
    else
        fail(UpdateFailure::Storage);
}

void UpdateClient::onResourceResponse(const net::Url&, u16 status, const net::HeaderList& headers)
{
    if (!m_loading || (downloads() ? acceptPackageResponse(status, headers) : status == kOk))
        return;
    stopLoading();
    if (downloads() && (status == kRangeNotSatisfiable || status == kPartialContent)) {
        restartPackage(UpdateFailure::Network);
        return;
    }
    const UpdateFailure failure = failureOf(status);
    if (failure == UpdateFailure::Missing || (failure == UpdateFailure::Busy && !downloads()))
        fail(failure);
    else
        retryOrFail(failure);
}

bool UpdateClient::acceptPackageResponse(u16 status, const net::HeaderList& headers)
{
    if (status == kPartialContent)
        return startsAt(headers.get("content-range"), m_received);
    if (status != kOk)
        return false;
    m_received = 0;
    m_attemptStart = 0;
    m_file.truncate(0);
    return true;
}

void UpdateClient::onResourceData(const u8* data, usize length)
{
    if (!m_loading)
        return;
    if (downloads()) {
        keepPackageData(data, length);
        return;
    }
    if (m_feed.size() + length > kMaximumFeed) {
        stopLoading();
        fail(UpdateFailure::Missing);
        return;
    }
    m_feed.append(reinterpret_cast<const char*>(data), length);
}

void UpdateClient::keepPackageData(const u8* data, usize length)
{
    if (length > m_release.size - m_received) {
        stopLoading();
        restartPackage(UpdateFailure::Damaged);
        return;
    }
    if (!m_file.writeAllAt(m_received, data, length)) {
        stopLoading();
        fail(UpdateFailure::Storage);
        return;
    }
    m_received += length;
    const u64 now = platform::monotonicMilliseconds();
    if (now - m_reported < kReportInterval)
        return;
    m_reported = now;
    report(m_phase);
}

void UpdateClient::onResourceFinished(net::NetError error)
{
    if (!m_loading)
        return;
    m_loading = false;
    if (error != net::NetError::None) {
        const UpdateFailure failure = failureOf(error);
        if (failure == UpdateFailure::Network)
            retryOrFail(failure);
        else
            fail(failure);
        return;
    }
    if (!downloads())
        finishCheck();
    else if (m_received == m_release.size)
        finishPackage();
    else
        retryOrFail(UpdateFailure::Network);
}

void UpdateClient::finishCheck()
{
    if (!readRelease(viewOf(m_feed), viewOf(m_packages), m_release)) {
        fail(UpdateFailure::Missing);
        return;
    }
    m_phase = UpdatePhase::Idle;
    report(UpdatePhase::Checked);
}

void UpdateClient::finishPackage()
{
    if (!m_file.truncate(m_release.size) || !m_file.sync()) {
        fail(UpdateFailure::Storage);
        return;
    }
    report(UpdatePhase::Verifying);
    m_timer = m_network.loop.schedule(0, &verify, this);
}

void UpdateClient::verify(void* self)
{
    UpdateClient& client = *static_cast<UpdateClient*>(self);
    client.m_timer = {};
    if (!packageHasDigest(client.m_path.data(), client.m_release.digest)) {
        if (client.m_downloadedAnew) {
            platform::removeFile(client.m_path.data());
            client.fail(UpdateFailure::Damaged);
            return;
        }
        client.m_downloadedAnew = true;
        client.restartPackage(UpdateFailure::Damaged);
        return;
    }
    UpdateState state;
    if (!readPackageInformation(client.m_path.data(), state.information)) {
        platform::removeFile(client.m_path.data());
        client.fail(UpdateFailure::Damaged);
        return;
    }
    client.m_file.close();
    client.m_phase = UpdatePhase::Idle;
    state.phase = UpdatePhase::Downloaded;
    state.received = client.m_received;
    state.release = client.m_release.clone();
    client.m_listener.updateChanged(move(state));
}

void UpdateClient::fail(UpdateFailure failure)
{
    m_file.close();
    if (downloads() && failure == UpdateFailure::Storage)
        platform::removeFile(m_path.data());
    m_phase = UpdatePhase::Idle;
    report(UpdatePhase::Failed, failure);
}

void UpdateClient::report(UpdatePhase phase, UpdateFailure failure)
{
    UpdateState state;
    state.phase = phase;
    state.failure = failure;
    state.received = m_received;
    state.release = m_release.clone();
    m_listener.updateChanged(move(state));
}

}
