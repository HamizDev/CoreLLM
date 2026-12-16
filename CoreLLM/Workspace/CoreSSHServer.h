#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Developer 版内置的 SSH / SFTP 服务（基于 libssh，进程内运行，不需要越狱或外部 sshd）。
/// 默认监听 2222（被占用时顺延），用户 mobile / root / corellm，默认密码 alpine。
FOUNDATION_EXPORT BOOL CoreSSHServerStart(void);
FOUNDATION_EXPORT void CoreSSHServerStop(void);
FOUNDATION_EXPORT BOOL CoreSSHServerIsRunning(void);
FOUNDATION_EXPORT NSInteger CoreSSHServerPort(void);
FOUNDATION_EXPORT void CoreSSHServerSetPort(NSInteger port);
FOUNDATION_EXPORT NSString *CoreSSHServerURL(void);
FOUNDATION_EXPORT NSString * _Nullable CoreSSHServerLastError(void);
FOUNDATION_EXPORT NSString *CoreSSHServerStatusText(void);

/// 进程内 a-Shell / ios_system 运行时全局互斥锁：App 终端桥与内置 SSH 服务共用，
/// 避免两个线程同时调用 ios_popen / ios_system 把会话状态弄乱而卡死。
FOUNDATION_EXPORT void CoreIOSRuntimeLock(void);
FOUNDATION_EXPORT void CoreIOSRuntimeUnlock(void);
/// 共享读锁：允许多个 dash/sh 命令并发执行（仅在需要修改进程 cwd 或 SSH 独占时用写锁）。
FOUNDATION_EXPORT void CoreIOSRuntimeReaderLock(void);
FOUNDATION_EXPORT void CoreIOSRuntimeReaderUnlock(void);
/// 内置工具链（xcodebuild/clang/codesign/bash 等）执行期间允许嵌套调用 ios_system 而跳过读写锁。
FOUNDATION_EXPORT void CoreIOSRuntimeToolchainEnter(void);
FOUNDATION_EXPORT void CoreIOSRuntimeToolchainExit(void);
FOUNDATION_EXPORT int CoreIOSRuntimeToolchainActive(void);

NS_ASSUME_NONNULL_END
