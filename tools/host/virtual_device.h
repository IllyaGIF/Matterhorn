#pragma once

#include "engine_host.h"
#include "platform/clock.h"
#include "virtual_media.h"

#include <set>
#include <sstream>
#include <string>

#include <stdio.h>
#include <sys/time.h>

namespace host {

class VirtualDevice {
public:
    explicit VirtualDevice(mh::app::EngineHost& engine)
        : m_engine(engine)
    {
    }

    bool execute(const std::string& name, std::istringstream& words)
    {
        if (name == "media")
            return VirtualMedia::execute(words);
        if (name == "location")
            return setLocation(words);
        if (name == "notification")
            return changeNotification(words);
        if (name == "sensor")
            return changeSensor(words);
        if (name == "permission")
            return setPermission(words);
        if (name == "answer")
            return answer(words);
        if (name == "restore")
            return restore();
        return false;
    }

    void handle(const mh::device::Request& request)
    {
        switch (request.type) {
        case mh::device::Request::Type::AskPermission:
            m_question = request.id;
            fprintf(stderr, "[host] permission %u %u %.*s\n", request.id, static_cast<unsigned>(request.topic),
                static_cast<int>(request.origin.size()), request.origin.data());
            break;
        case mh::device::Request::Type::CancelPermission:
            fprintf(stderr, "[host] permission cancelled %u\n", request.id);
            break;
        case mh::device::Request::Type::Location:
            m_locating = request.location != mh::device::LocationMode::Off;
            fprintf(stderr, "[host] location %s\n", !m_locating ? "off" : request.location == mh::device::LocationMode::Precise ? "precise" : "coarse");
            reportLocation();
            break;
        case mh::device::Request::Type::Sensors:
            m_demand = request.sensors;
            describeDemand();
            reportSensors(everySensor);
            break;
        case mh::device::Request::Type::ShowNotification:
            show(request.notification);
            break;
        case mh::device::Request::Type::CloseNotification:
            reportNotification(request.id, mh::device::NotificationEvent::Closed);
            break;
        }
    }

private:
    static bool readNumber(std::istringstream& words, double& value)
    {
        std::string text;
        if (!(words >> text))
            return false;
        value = text == "-" ? __builtin_nan("") : strtod(text.c_str(), nullptr);
        return true;
    }

    static double wallClockMilliseconds()
    {
        timeval now {};
        gettimeofday(&now, nullptr);
        return static_cast<double>(now.tv_sec) * 1000.0 + static_cast<double>(now.tv_usec / 1000);
    }

    bool setLocation(std::istringstream& words)
    {
        const std::istringstream::pos_type start = words.tellg();
        std::string mode;
        words >> mode;
        m_location = {};
        m_silent = mode == "silent";
        if (mode == "denied") {
            m_location.status = mh::device::LocationStatus::Denied;
        } else if (!m_silent && mode != "unavailable") {
            words.clear();
            words.seekg(start);
            m_location.status = mh::device::LocationStatus::Found;
            if (!readNumber(words, m_location.latitude) || !readNumber(words, m_location.longitude) || !readNumber(words, m_location.accuracy))
                return false;
            double* const optional[] = { &m_location.altitude, &m_location.altitudeAccuracy, &m_location.heading, &m_location.speed };
            for (double* value : optional) {
                if (!readNumber(words, *value))
                    break;
            }
        }
        reportLocation();
        return true;
    }

    void reportLocation()
    {
        if (!m_locating || m_silent)
            return;
        mh::device::Report report;
        report.type = mh::device::Report::Type::Location;
        report.location = m_location;
        report.location.epochMilliseconds = wallClockMilliseconds();
        m_engine.reportDevice(mh::move(report));
    }

    bool setPermission(std::istringstream& words)
    {
        std::string name;
        std::string state;
        std::string origin;
        if (!(words >> name >> state >> origin))
            return false;
        mh::device::FeatureMask features = 0;
        for (mh::u32 index = 0; index < mh::device::kFeatureCount; ++index) {
            const auto feature = static_cast<mh::device::Feature>(index);
            if (mh::device::featureName(feature) == mh::StringView(name.data(), name.size()))
                features = mh::device::maskOf(feature);
        }
        if (features & mh::device::kMotionFeatures)
            features = mh::device::kMotionFeatures;
        m_origins.insert(origin);
        m_engine.setPermission(mh::StringView(origin.data(), origin.size()), features,
            state == "granted" ? mh::device::PermissionState::Granted : state == "denied" ? mh::device::PermissionState::Denied : mh::device::PermissionState::Prompt);
        return features != 0;
    }

    void show(const mh::device::NotificationContent& content)
    {
        fprintf(stderr, "[host] notification %u title=%.*s body=%.*s tag=%.*s\n", content.id, static_cast<int>(content.title.size()), content.title.data(),
            static_cast<int>(content.body.size()), content.body.data(), static_cast<int>(content.tag.size()), content.tag.data());
        if (m_refusesNotifications) {
            reportNotification(content.id, mh::device::NotificationEvent::Failed);
            return;
        }
        m_notification = content.id;
        reportNotification(content.id, mh::device::NotificationEvent::Shown);
    }

    bool changeNotification(std::istringstream& words)
    {
        std::string action;
        words >> action;
        if (action == "refuse") {
            m_refusesNotifications = true;
            return true;
        }
        if (action == "click")
            reportNotification(m_notification, mh::device::NotificationEvent::Clicked);
        reportNotification(m_notification, mh::device::NotificationEvent::Closed);
        return action == "click" || action == "dismiss";
    }

    void reportNotification(mh::u32 id, mh::device::NotificationEvent event)
    {
        mh::device::Report report;
        report.type = mh::device::Report::Type::Notification;
        report.id = id;
        report.event = event;
        m_engine.reportDevice(mh::move(report));
    }

    struct Sensor {
        bool exists { false };
        bool connected { false };
        bool hasReading { false };
        float minimum { 0 };
        float maximum { 0 };
        double values[4] {};
        mh::u64 time { 0 };
    };

    static constexpr mh::u8 everySensor = (1u << mh::device::kSensorCount) - 1;

    static mh::u32 sensorIndex(const std::string& name)
    {
        static const char* const names[mh::device::kSensorCount] = { "accelerometer", "linear-acceleration", "gravity", "gyroscope", "magnetometer",
            "relative-orientation", "absolute-orientation" };
        mh::u32 index = 0;
        while (index < mh::device::kSensorCount && name != names[index])
            ++index;
        return index;
    }

    float frequencyOf(mh::u32 index) const
    {
        const Sensor& sensor = m_sensors[index];
        const float wanted = m_demand.frequencies[index];
        if (wanted <= 0 || !sensor.connected)
            return 0;
        const float atLeast = wanted < sensor.minimum ? sensor.minimum : wanted;
        return sensor.maximum > 0 && atLeast > sensor.maximum ? sensor.maximum : atLeast;
    }

    void describeDemand() const
    {
        fprintf(stderr, "[host] sensors");
        for (const float frequency : m_demand.frequencies)
            fprintf(stderr, " %g", frequency);
        fprintf(stderr, "\n");
    }

    bool changeSensor(std::istringstream& words)
    {
        std::string action;
        std::string name;
        words >> action >> name;
        const mh::u32 index = sensorIndex(name);
        if (index == mh::device::kSensorCount)
            return false;
        Sensor& sensor = m_sensors[index];
        if (action == "create") {
            sensor = {};
            sensor.exists = true;
            words >> sensor.connected >> sensor.minimum >> sensor.maximum;
            reportSensors(0);
        } else if (action == "remove") {
            sensor = {};
            reportSensors(0);
        } else if (action == "update") {
            for (double& value : sensor.values)
                words >> value;
            sensor.hasReading = true;
            sensor.time = mh::platform::monotonicMicroseconds();
            reportSensors(static_cast<mh::u8>(1u << index));
        } else if (action == "inform") {
            std::string token;
            words >> token;
            fprintf(stderr, "[host] answer %s {\"requestedSamplingFrequency\": %.9g}\n", token.c_str(), frequencyOf(index));
        }
        return true;
    }

    void reportSensors(mh::u8 changed)
    {
        if (m_demand.isEmpty())
            return;
        mh::device::Report report;
        report.type = mh::device::Report::Type::Sensors;
        for (mh::u32 index = 0; index < mh::device::kSensorCount; ++index) {
            const Sensor& sensor = m_sensors[index];
            const mh::u8 bit = static_cast<mh::u8>(1u << index);
            if (!sensor.connected)
                continue;
            report.sensors.supported |= bit;
            if (!(changed & bit) || !sensor.hasReading || m_demand.frequencies[index] <= 0)
                continue;
            const double* const values = sensor.values;
            report.sensors.set(static_cast<mh::device::SensorKind>(index), values[0], values[1], values[2], values[3]);
            report.sensors.microseconds = mh::max(report.sensors.microseconds, sensor.time);
        }
        m_engine.reportDevice(mh::move(report));
    }

    bool restore()
    {
        for (Sensor& sensor : m_sensors)
            sensor = {};
        m_refusesNotifications = false;
        m_location = {};
        m_silent = false;
        reportLocation();
        const mh::device::FeatureMask everything = (1u << mh::device::kFeatureCount) - 1;
        for (const std::string& origin : m_origins)
            m_engine.setPermission(mh::StringView(origin.data(), origin.size()), everything, mh::device::PermissionState::Prompt);
        m_origins.clear();
        return true;
    }

    bool answer(std::istringstream& words)
    {
        std::string decision;
        words >> decision;
        mh::device::Report report;
        report.type = mh::device::Report::Type::Permission;
        report.id = m_question;
        report.granted = decision == "granted";
        m_engine.reportDevice(mh::move(report));
        return true;
    }

    mh::app::EngineHost& m_engine;
    mh::device::LocationReport m_location;
    mh::device::SensorDemand m_demand;
    mh::u32 m_notification { 0 };
    bool m_refusesNotifications { false };
    Sensor m_sensors[mh::device::kSensorCount];
    std::set<std::string> m_origins;
    mh::u32 m_question { 0 };
    bool m_locating { false };
    bool m_silent { false };
};

}
