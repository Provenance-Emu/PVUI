import Testing
import os
import Foundation

/// Tests verifying the OSAllocatedUnfairLock migration from NSLock/objc_sync patterns.
///
/// These tests exercise the lock semantics in isolation — no Realm or UIKit needed.
/// They validate:
/// - withLock { } guards critical sections from concurrent mutation
/// - withLock { } returns values correctly (used to replace bare lock/unlock pairs)
/// - Re-entrance is NOT attempted (OSAllocatedUnfairLock is non-reentrant by design)
@Suite("Lock Migration Tests — OSAllocatedUnfairLock")
struct PVUILockMigrationTests {

    // MARK: - withLock returns value

    @Test("withLock correctly returns computed value")
    func withLockReturnsValue() {
        let lock = OSAllocatedUnfairLock(initialState: 0)

        let result = lock.withLock { counter in
            counter += 1
            return counter
        }

        #expect(result == 1)
        #expect(lock.withLock { $0 } == 1)
    }

    @Test("withLock returns Bool for test-and-set pattern")
    func withLockTestAndSet() {
        let lock = OSAllocatedUnfairLock(initialState: false)

        // Simulates the markFramePresented() first-frame pattern
        let shouldPost = lock.withLock { didPost in
            let result = !didPost
            if result { didPost = true }
            return result
        }

        #expect(shouldPost == true)
        #expect(lock.withLock { $0 })

        // Second call: shouldPost should be false
        let shouldPost2 = lock.withLock { didPost in
            let result = !didPost
            if result { didPost = true }
            return result
        }

        #expect(shouldPost2 == false)
    }

    // MARK: - Concurrent mutation safety

    @Test("withLock serialises concurrent mutations to a counter")
    func concurrentCounterSafety() async {
        let lock = OSAllocatedUnfairLock(initialState: 0)
        let iterations = 1000

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<iterations {
                group.addTask {
                    lock.withLock { $0 += 1 }
                }
            }
        }

        #expect(lock.withLock { $0 } == iterations)
    }

    @Test("withLock serialises concurrent writes to a dictionary cache")
    func concurrentDictionarySafety() async {
        let lock = OSAllocatedUnfairLock(initialState: [Int: String]())
        let count = 500

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<count {
                group.addTask {
                    lock.withLock { $0[i] = "value-\(i)" }
                }
            }
        }

        // All entries should have been written
        #expect(lock.withLock { $0.count } == count)
    }

    // MARK: - Frame-timestamp ring-buffer pattern

    /// Replicates the PVGPUViewController frame-timestamp accumulation
    /// protected by OSAllocatedUnfairLock, replacing NSLock bare pairs.
    @Test("Frame timestamp ring buffer is concurrency-safe")
    func frameTimestampRingBuffer() async {
        let lock = OSAllocatedUnfairLock(initialState: [Double]())
        let maxCount = 60
        let frameCount = 300

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<frameCount {
                group.addTask {
                    lock.withLock { timestamps in
                        timestamps.append(Double(i))
                        if timestamps.count > maxCount {
                            timestamps.removeFirst()
                        }
                    }
                }
            }
        }

        // After all tasks, the ring buffer must not exceed maxCount
        #expect(lock.withLock { $0.count } == maxCount)
    }

    // MARK: - Cache read/write isolation (simulates RealmSaveStateDriver)

    @Test("Cache check-then-insert does not produce duplicate entries under concurrency")
    func cacheCheckThenInsert() async {
        let lock = OSAllocatedUnfairLock(initialState: (cache: [String: Int](), insertCount: 0))

        let key = "test-id"
        let workerCount = 100

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<workerCount {
                group.addTask {
                    lock.withLock { state in
                        if state.cache[key] == nil {
                            state.cache[key] = i
                            state.insertCount += 1
                        }
                    }
                }
            }
        }

        // Exactly one worker should have inserted
        let state = lock.withLock { $0 }
        #expect(state.insertCount == 1)
        #expect(state.cache[key] != nil)
    }

    // MARK: - Task-ID guard pattern (simulates RealmSaveStateDriver.isTaskActive)

    @Test("Task-ID guard allows only the active task")
    func taskIdGuard() {
        let lock = OSAllocatedUnfairLock(initialState: (currentTaskId: UUID(), task: Task<Void, Never>?.none))

        // Simulate starting a new task
        let newId = UUID()
        lock.withLock { $0.currentTaskId = newId }

        // Create a dummy task
        lock.withLock { $0.task = Task {} }

        // isTaskActive: same id → active
        let active = lock.withLock { state in
            guard state.task != nil else { return false }
            return newId == state.currentTaskId
        }
        #expect(active == true)

        // Simulate task replacement
        let replacedId = UUID()
        lock.withLock { $0.currentTaskId = replacedId }

        // Old task id is now stale
        let stale = lock.withLock { state in
            guard state.task != nil else { return false }
            return newId == state.currentTaskId  // newId != replacedId
        }
        #expect(stale == false)

        lock.withLock { $0.task }?.cancel()
    }

    // MARK: - deinit pattern (simulates RealmSaveStateDriver.deinit)

    @Test("deinit pattern cancels and nils task under lock")
    func deinitTaskCancellation() {
        let lock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: Task { try? await Task.sleep(nanoseconds: 10_000_000_000) })

        // Simulate deinit
        lock.withLock { conversionTask in
            conversionTask?.cancel()
            conversionTask = nil
        }

        #expect(lock.withLock { $0 } == nil)
    }
}
