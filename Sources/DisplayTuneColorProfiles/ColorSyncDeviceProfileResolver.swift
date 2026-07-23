import Foundation

public enum ColorSyncDeviceProfileResolver {
    public static func activeProfileURL(
        customProfiles: [String: Any],
        factoryProfiles: [String: Any],
        defaultProfileIDKey: String,
        profileURLKey: String
    ) -> URL? {
        guard
            let profileID = defaultProfileID(
                in: factoryProfiles,
                defaultProfileIDKey: defaultProfileIDKey
            )
        else {
            return nil
        }

        if
            let customValue = customProfiles[profileID],
            !(customValue is NSNull),
            let customURL = urlValue(customValue)
        {
            return customURL
        }

        guard
            let profileInfo = factoryProfiles[profileID] as? [String: Any]
        else {
            return nil
        }
        return urlValue(profileInfo[profileURLKey])
    }

    public static func defaultProfileID(
        in factoryProfiles: [String: Any],
        defaultProfileIDKey: String
    ) -> String? {
        if let value = factoryProfiles[defaultProfileIDKey] as? String {
            return value
        }
        if let value = factoryProfiles[defaultProfileIDKey] as? NSNumber {
            return value.stringValue
        }
        return factoryProfiles.keys.first(where: {
            $0 != defaultProfileIDKey
        })
    }

    private static func urlValue(_ value: Any?) -> URL? {
        switch value {
        case let url as URL:
            return url
        case let string as String:
            if let url = URL(string: string), url.scheme != nil {
                return url
            }
            return URL(fileURLWithPath: string)
        default:
            return nil
        }
    }
}
