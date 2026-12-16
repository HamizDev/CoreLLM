import Foundation
import Metal
import os
import Security
import UIKit

@_silgen_name("SecTaskCreateFromSelf")
private func _SecTaskCreateFromSelf(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?

@_silgen_name("SecTaskCopyValueForEntitlement")
private func _SecTaskCopyValueForEntitlement(_ task: CFTypeRef?,
                                             _ entitlement: CFString,
                                             _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFTypeRef>?

enum Hardware {
    static let physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    static let launchAvailable: UInt64 = UInt64(max(0, os_proc_available_memory()))

    static var physicalGB: Double { Double(physicalMemory) / 1_000_000_000.0 }
    static var launchAvailableGB: Double { Double(launchAvailable) / 1_000_000_000.0 }
    static var budgetGB: Double { max(0, launchAvailableGB - 0.35) }

    static func availableBytes() -> UInt64 {
        UInt64(max(0, os_proc_available_memory()))
    }

    static func availableGB() -> Double {
        Double(availableBytes()) / 1_000_000_000.0
    }

    static func footprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }

    static var metalDevice: MTLDevice? { MTLCreateSystemDefaultDevice() }
    static var metalName: String { metalDevice?.name ?? "无 Metal 设备" }
    static var metalWorkingSet: UInt64 { metalDevice?.recommendedMaxWorkingSetSize ?? 0 }
    static var maxBufferLength: UInt64 { UInt64(metalDevice?.maxBufferLength ?? 0) }

    static var deviceIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }

    static var marketingName: String {
        let map = [
            "iPhone19,7": "iPhone 18 Pro Max",
            "iPhone19,3": "iPhone 18 Pro Max",
            "iPhone19,2": "iPhone 18 Pro",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max"
        ]
        return map[deviceIdentifier] ?? deviceIdentifier
    }

    static var isIPhone17ProSeries: Bool {
        deviceIdentifier == "iPhone18,1" || deviceIdentifier == "iPhone18,2"
    }

    static var isIPhone18ProSeries: Bool {
        deviceIdentifier == "iPhone19,2" || deviceIdentifier == "iPhone19,3" || deviceIdentifier == "iPhone19,7"
    }

    static var isFlagship12GB: Bool {
        isIPhone17ProSeries || isIPhone18ProSeries || physicalGB >= 11.0
    }

    static var chipName: String {
        if isIPhone18ProSeries { return "A20 Pro" }
        if isIPhone17ProSeries { return "A19 Pro" }
        return metalName
    }

    struct InferenceProfile {
        let batchSize: Int
        let ubatchSize: Int
        let maxGPUDecodeThreads: Int
        let batchThreads: Int
        let label: String
    }

    /// 针对 iPhone 17 Pro Max (A19 Pro / 12GB / 均热板) 等 12GB 旗舰机型优化 Metal 批处理与线程调度。
    static var inferenceProfile: InferenceProfile {
        if isIPhone17ProSeries || isIPhone18ProSeries {
            return InferenceProfile(
                batchSize: 1024,
                ubatchSize: 512,
                maxGPUDecodeThreads: 2,
                batchThreads: 4,
                label: "\(chipName) · 1024/512 · 2P/4B"
            )
        }
        if physicalGB >= 11.0 {
            return InferenceProfile(
                batchSize: 1024,
                ubatchSize: 512,
                maxGPUDecodeThreads: 2,
                batchThreads: 4,
                label: "12GB+ · 1024/512"
            )
        }
        return InferenceProfile(
            batchSize: 512,
            ubatchSize: 256,
            maxGPUDecodeThreads: 4,
            batchThreads: 4,
            label: "Standard · 512/256"
        )
    }

    static var osVersion: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    static var thermalText: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "正常"
        case .fair: return "温热"
        case .serious: return "偏热"
        case .critical: return "过热"
        @unknown default: return "未知"
        }
    }

    static var thermalState: ProcessInfo.ThermalState {
        ProcessInfo.processInfo.thermalState
    }

    static var lowPowerMode: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    static func hasEntitlement(_ key: String) -> Bool {
        guard let taskRef = _SecTaskCreateFromSelf(nil) else { return false }
        let task = taskRef.takeRetainedValue()
        guard let valueRef = _SecTaskCopyValueForEntitlement(task, key as CFString, nil) else { return false }
        let value = valueRef.takeRetainedValue()
        if let number = value as? NSNumber { return number.boolValue }
        if let bool = value as? Bool { return bool }
        return true
    }

    static var hasIncreasedMemoryLimit: Bool {
        hasEntitlement("com.apple.developer.kernel.increased-memory-limit")
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    static func formatGB(_ value: Double) -> String {
        String(format: "%.1f GB", value)
    }
}
