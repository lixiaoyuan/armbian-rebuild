#pragma once
#include <cstddef>
namespace android::hardware {
void configureRpcThreadpool(size_t maxThreads, bool callerWillJoin);
void joinRpcThreadpool();
}
