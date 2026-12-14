import Testing
@testable import DeskCore

@Suite struct CPUUsageTests {
    @Test func busyFractionFromDeltas() {
        let a = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
        let b = CPUTicks(user: 160, system: 80, idle: 890, nice: 60)   // busy 100, idle 90
        #expect(CPUUsage.busyFraction(from: a, to: b) == 100.0 / 190.0)
    }

    @Test func zeroDeltaIsUnavailable() {
        let a = CPUTicks(user: 1, system: 2, idle: 3, nice: 4)
        #expect(CPUUsage.busyFraction(from: a, to: a) == nil)
    }

    @Test func fullyIdleIsZeroAndFullyBusyIsOne() {
        let a = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        #expect(CPUUsage.busyFraction(from: a, to: CPUTicks(user: 0, system: 0, idle: 50, nice: 0)) == 0)
        #expect(CPUUsage.busyFraction(from: a, to: CPUTicks(user: 30, system: 20, idle: 0, nice: 0)) == 1)
    }

    @Test func counterWrapUsesWrappingDelta() {
        let a = CPUTicks(user: UInt32.max - 9, system: 0, idle: UInt32.max - 29, nice: 0)
        let b = CPUTicks(user: 10, system: 0, idle: 10, nice: 0)   // user +20, idle +40
        #expect(CPUUsage.busyFraction(from: a, to: b) == 20.0 / 60.0)
    }
}

@Suite struct MemoryBreakdownTests {
    let pageSize: UInt64 = 16_384

    @Test func usedIsAppPlusWiredPlusCompressed() {
        let pages = VMPageCounts(free: 1000, wired: 100, compressed: 50, purgeable: 20, external: 300, internal: 220)
        let m = MemoryBreakdown(pages: pages, pageSize: pageSize, physicalMemory: 16 << 30)
        #expect(m.app == 200 * pageSize)
        #expect(m.wired == 100 * pageSize)
        #expect(m.compressed == 50 * pageSize)
        #expect(m.used == 350 * pageSize)
        #expect(m.cached == 320 * pageSize)   // file-backed + purgeable, not counted as used
        #expect(m.usedFraction == Double(350 * pageSize) / Double(16 << 30))
    }

    @Test func pageSizeIsNotAssumed() {
        let pages = VMPageCounts(wired: 10)
        #expect(MemoryBreakdown(pages: pages, pageSize: 4096, physicalMemory: 1).wired == 40_960)
        #expect(MemoryBreakdown(pages: pages, pageSize: 16_384, physicalMemory: 1).wired == 163_840)
    }

    @Test func purgeableAboveInternalClampsAppToZero() {
        let m = MemoryBreakdown(pages: VMPageCounts(purgeable: 50, internal: 10), pageSize: pageSize, physicalMemory: 1 << 30)
        #expect(m.app == 0)
    }

    @Test func unknownTotalHasNoFraction() {
        #expect(MemoryBreakdown(pages: VMPageCounts(wired: 1), pageSize: pageSize, physicalMemory: 0).usedFraction == nil)
    }
}

@Suite struct StorageAndBatteryTests {
    @Test func storageUsed() {
        let s = StorageUsage(total: 500, available: 125)
        #expect(s.used == 375)
        #expect(s.usedFraction == 0.75)
        #expect(StorageUsage(total: 100, available: 200).used == 0)
        #expect(StorageUsage(total: 0, available: 0).usedFraction == nil)
    }

    @Test func batteryStates() {
        #expect(BatteryStatus(currentCapacity: 84, maxCapacity: 100, isCharging: true, isCharged: false,
                              onExternalPower: true) == BatteryStatus(percent: 84, state: .charging))
        #expect(BatteryStatus(currentCapacity: 100, maxCapacity: 100, isCharging: false, isCharged: true,
                              onExternalPower: true)?.state == .charged)
        #expect(BatteryStatus(currentCapacity: 80, maxCapacity: 100, isCharging: false, isCharged: false,
                              onExternalPower: true)?.state == .pluggedIn)
        #expect(BatteryStatus(currentCapacity: 3, maxCapacity: 4, isCharging: false, isCharged: false,
                              onExternalPower: false) == BatteryStatus(percent: 75, state: .onBattery))
    }

    @Test func batteryRejectsNonsense() {
        #expect(BatteryStatus(currentCapacity: nil, maxCapacity: 100, isCharging: false, isCharged: false, onExternalPower: false) == nil)
        #expect(BatteryStatus(currentCapacity: 50, maxCapacity: 0, isCharging: false, isCharged: false, onExternalPower: false) == nil)
        #expect(BatteryStatus(currentCapacity: 120, maxCapacity: 100, isCharging: false, isCharged: false, onExternalPower: false)?.percent == 100)
    }
}

@Suite struct NetworkThroughputTests {
    func counters(_ values: [String: (UInt64, UInt64)], _ width: NetworkCounters.Width = .bits64) -> NetworkCounters {
        NetworkCounters(interfaces: values.mapValues { InterfaceCounters(received: $0.0, sent: $0.1) }, width: width)
    }

    @Test func sumsInterfacesOverInterval() {
        let a = counters(["en0": (1000, 100), "en1": (0, 0)])
        let b = counters(["en0": (5000, 300), "en1": (2000, 100)])
        #expect(NetworkThroughput.rate(from: a, to: b, interval: 2) == NetworkRate(received: 3000, sent: 150))
    }

    @Test func nonPositiveIntervalIsUnavailable() {
        let a = counters(["en0": (0, 0)])
        let b = counters(["en0": (10, 10)])
        #expect(NetworkThroughput.rate(from: a, to: b, interval: 0) == nil)
        #expect(NetworkThroughput.rate(from: a, to: b, interval: -1) == nil)
        #expect(NetworkThroughput.rate(from: a, to: b, interval: .nan) == nil)
    }

    @Test func appearingAndDisappearingInterfacesAreSkipped() {
        let a = counters(["en0": (100, 100), "utun3": (9_999, 9_999)])
        let b = counters(["en0": (200, 150), "en5": (7_777, 7_777)])
        #expect(NetworkThroughput.rate(from: a, to: b, interval: 1) == NetworkRate(received: 100, sent: 50))
    }

    @Test func thirtyTwoBitWrap() {
        let a = counters(["en0": (UInt64(UInt32.max) - 99, 10)], .bits32)
        let b = counters(["en0": (400, 20)], .bits32)
        #expect(NetworkThroughput.rate(from: a, to: b, interval: 1) == NetworkRate(received: 500, sent: 10))
    }

    @Test func sixtyFourBitFieldsHoldingWrappedValues() {
        let a = counters(["en0": (UInt64(UInt32.max) - 1023, 0)])
        let b = counters(["en0": (1024, 0)])
        #expect(NetworkThroughput.rate(from: a, to: b, interval: 1)?.received == 2048)
    }

    @Test func sixtyFourBitResetIsSkipped() {
        let a = counters(["en0": (10_000_000_000, 5), "en1": (0, 0)])
        let b = counters(["en0": (100, 6), "en1": (10, 10)])
        #expect(NetworkThroughput.rate(from: a, to: b, interval: 1) == NetworkRate(received: 10, sent: 10))
    }

    @Test func mismatchedWidthIsUnavailable() {
        #expect(NetworkThroughput.rate(from: counters([:], .bits32), to: counters([:]), interval: 1) == nil)
    }
}

@Suite struct MetricFormatTests {
    @Test func decimalBytes() {
        #expect(MetricFormat.bytes(512, base: .decimal) == "512 B")
        #expect(MetricFormat.bytes(1_500_000, base: .decimal) == "1.5 MB")
        #expect(MetricFormat.bytes(494_384_795_648, base: .decimal) == "494 GB")
        #expect(MetricFormat.bytes(2_000_000_000_000, base: .decimal) == "2.0 TB")
    }

    @Test func binaryBytes() {
        #expect(MetricFormat.bytes(1024, base: .binary) == "1.0 KB")
        #expect(MetricFormat.bytes(17_179_869_184, base: .binary) == "16 GB")
        #expect(MetricFormat.bytes(3_865_051_136, base: .binary) == "3.6 GB")
    }

    @Test func usedOfTotal() {
        #expect(MetricFormat.usedOfTotal(9_410_740_224, 17_179_869_184, base: .binary) == "8.8 / 16 GB")
        #expect(MetricFormat.usedOfTotal(456_841_043_904, 494_384_795_648, base: .decimal) == "457 / 494 GB")
    }

    @Test func rates() {
        #expect(MetricFormat.rate(0) == "0 B/s")
        #expect(MetricFormat.rate(34_200) == "34 KB/s")
        #expect(MetricFormat.rate(1_234_567) == "1.2 MB/s")
        #expect(MetricFormat.rate(.infinity) == "—")
    }

    @Test func percent() {
        #expect(MetricFormat.percent(0.234) == "23%")
        #expect(MetricFormat.percent(1.7) == "100%")
        #expect(MetricFormat.percent(-1) == "0%")
    }

    @Test func uptime() {
        #expect(MetricFormat.uptime(3 * 86_400 + 4 * 3_600 + 59 * 60) == "3d 4h")
        #expect(MetricFormat.uptime(4 * 3_600 + 12 * 60) == "4h 12m")
        #expect(MetricFormat.uptime(12 * 60 + 5) == "12m")
        #expect(MetricFormat.uptime(30) == "<1m")
        #expect(MetricFormat.uptime(-5) == "<1m")
        #expect(Uptime.seconds(bootTime: 100, now: 50) == 0)
        #expect(Uptime.seconds(bootTime: 100, now: 160) == 60)
    }
}
