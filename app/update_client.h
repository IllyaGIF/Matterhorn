#pragma once

#include "net/resource_loader.h"
#include "platform/file.h"
#include "release.h"

namespace mh::app {

enum class UpdatePhase : u8 {
    Idle,
    Checking,
    Checked,
    Downloading,
    Verifying,
    Downloaded,
    Failed,
};

enum class UpdateFailure : u8 {
    None,
    Network,
    Certificate,
    Clock,
    Busy,
    Missing,
    Storage,
    Damaged,
};

struct UpdateState {
    UpdatePhase phase { UpdatePhase::Idle };
    UpdateFailure failure { UpdateFailure::None };
    u64 received { 0 };
    Release release;
    Vector<u8> information;
};

class UpdateListener {
public:
    virtual void updateChanged(UpdateState&& state) = 0;

protected:
    ~UpdateListener() = default;
};

class UpdateClient final : private net::ResourceClient {
public:
    UpdateClient(net::NetworkContext& network, UpdateListener& listener);
    ~UpdateClient();

    UpdateClient(const UpdateClient&) = delete;
    UpdateClient& operator=(const UpdateClient&) = delete;

    void check(const ReleaseSource& source);
    void download(Release&& release, const char* path);
    void cancel();

private:
    void onResourceRedirect(const net::Url&, u16) override {}
    void onResourceResponse(const net::Url& url, u16 status, const net::HeaderList& headers) override;
    void onResourceData(const u8* data, usize length) override;
    void onResourceFinished(net::NetError error) override;

    static void requestAgain(void* self);
    static void verify(void* self);

    bool openPackage();
    void request();
    void retryOrFail(UpdateFailure failure);
    void restartPackage(UpdateFailure failure);
    bool acceptPackageResponse(u16 status, const net::HeaderList& headers);
    void keepPackageData(const u8* data, usize length);
    void finishCheck();
    void finishPackage();
    void fail(UpdateFailure failure);
    void report(UpdatePhase phase, UpdateFailure failure = UpdateFailure::None);
    void cancelTimer();
    void stopLoading();
    bool downloads() const { return m_phase == UpdatePhase::Downloading; }

    static constexpr usize kMaximumFeed = 1024 * 1024;
    static constexpr u32 kCheckAttempts = 2;
    static constexpr u32 kDownloadAttempts = 6;
    static constexpr u32 kFirstRetryDelay = 1000;
    static constexpr u32 kLongestRetryDelay = 8000;
    static constexpr u64 kNoticeableProgress = 64 * 1024;
    static constexpr u32 kReportInterval = 250;

    net::NetworkContext& m_network;
    UpdateListener& m_listener;
    net::ResourceLoader m_loader;
    net::TimerId m_timer;
    platform::File m_file;
    Vector<char> m_address;
    Vector<char> m_packages;
    Vector<char> m_feed;
    Vector<char> m_path;
    Release m_release;
    u64 m_received { 0 };
    u64 m_attemptStart { 0 };
    u64 m_reported { 0 };
    u32 m_attempts { 0 };
    UpdatePhase m_phase { UpdatePhase::Idle };
    bool m_downloadedAnew { false };
    bool m_loading { false };
};

}
