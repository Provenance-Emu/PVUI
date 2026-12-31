import CloudKit
import PVLibrary
@testable import PVSwiftUI
import Testing

struct OnDemandDeletionTests {
    @Test @MainActor
    func failedDeleteKeepsDownloadStateAndCanBeRetried() async throws {
        let type = CloudKitSchema.RecordType.rom.rawValue
        let id = CKRecord.ID(recordName: type + "_test")
        let record = CloudKitRecordViewModel(
            recordID: id, recordType: type, title: "Test", subtitle: "",
            modificationDate: Date(), fileSize: 1, isDownloaded: true
        )
        var attempts = 0
        let model = CloudKitOnDemandViewModel { requested in
            #expect(requested == id)
            attempts += 1
            if attempts == 1 { throw CloudSyncError.networkUnavailable }
        }
        model.records = [record]
        do {
            try await model.deleteRecord(record)
            Issue.record("Expected the first attempt to fail")
        } catch CloudSyncError.networkUnavailable {}
        #expect(model.error != nil)
        #expect(model.records.first?.isDownloaded == true)
        #expect(model.records.first?.isDownloading == false)
        #expect(model.activeOperations.isEmpty)
        try await model.deleteRecord(record)
        #expect(attempts == 2)
        #expect(model.records.isEmpty)
        #expect(model.error == nil)
        #expect(model.activeOperations.isEmpty)
    }
}
