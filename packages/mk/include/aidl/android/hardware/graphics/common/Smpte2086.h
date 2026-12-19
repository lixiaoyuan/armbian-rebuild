#pragma once
namespace aidl::android::hardware::graphics::common {
class XyColor {
public:
    float x = 0.0f;
    float y = 0.0f;
};
class Smpte2086 {
public:
    XyColor primaryRed;
    XyColor primaryGreen;
    XyColor primaryBlue;
    XyColor whitePoint;
    float maxLuminance = 0.0f;
    float minLuminance = 0.0f;
};
}
