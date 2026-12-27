import Foundation

public enum ClearPowerVersion {
    /// Kept in sync with the repository's VERSION file by scripts/build-app.sh (-D flag not
    /// available for plain SwiftPM builds, so the value is substituted into this file).
    public static let string = "0.7.1"
    /// 0.8.1 controls charging directly through the Mechrevo EC; no helper is bundled.
    public static let minimumHelperVersion = "0.6.0"
}
