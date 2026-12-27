#pragma once
#include <cstdint>
namespace aidl::android::hardware::boot {
enum class MergeStatus : int32_t {
    NONE = 0,
    UNKNOWN = 1,
    SNAPSHOTTED = 2,
    MERGING = 3,
    CANCELLED = 4,
};
}
