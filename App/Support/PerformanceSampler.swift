import Darwin
import Foundation

/// CPU, memory and launch time for the ⌥ debug menu (M6: the PRD's performance targets). Sampled only
/// when asked, so measuring costs nothing while idle.
@MainActor
enum PerformanceSampler {
    private static var lastCPU: Double = cpuSeconds()
    private static var lastWall = Date()
    /// Seconds from process start to the end of `applicationDidFinishLaunching`.
    static var launchSeconds: Double?

    /// Average CPU use since the last call, in percent of one core.
    static func cpuPercentSinceLastSample() -> Double {
        let cpu = cpuSeconds(), now = Date()
        let wall = now.timeIntervalSince(lastWall)
        defer { lastCPU = cpu; lastWall = now }
        guard wall > 0.05 else { return 0 }
        return (cpu - lastCPU) / wall * 100
    }

    /// Memory macOS charges to Glide (the "Memory" column in Activity Monitor), in MB.
    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    static func noteLaunchFinished() {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return }
        let start = info.kp_proc.p_un.__p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        launchSeconds = Date().timeIntervalSince1970 - started
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return s(usage.ru_utime) + s(usage.ru_stime)
    }
}
