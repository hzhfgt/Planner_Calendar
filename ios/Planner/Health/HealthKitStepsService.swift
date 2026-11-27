import Foundation
import HealthKit

enum HealthKitAuthState: Equatable {
    case unavailable
    case notDetermined
    case requested
    case failed(String)
}

final class HealthKitStepsService {
    private let store: HKHealthStore?

    init() {
        self.store = HKHealthStore.isHealthDataAvailable() ? HKHealthStore() : nil
    }

    var isAvailable: Bool {
        store != nil
    }

    func requestAuthorization() async -> HealthKitAuthState {
        guard let store,
              let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            return .unavailable
        }
        do {
            try await store.requestAuthorization(toShare: [], read: [stepType])
            return .requested
        } catch {
            return .failed("无法请求「健康」步数权限：\(error.localizedDescription)")
        }
    }

    func fetchSteps(forDayKey dayKey: String) async throws -> Int {
        guard let store,
              let stepType = HKObjectType.quantityType(forIdentifier: .stepCount),
              let start = HealthDate.startOfDay(forDayKey: dayKey),
              let end = HealthDate.calendar.date(byAdding: .day, value: 1, to: start) else {
            return 0
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: stepType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, result, error in
                if let error {
                    // HKError.errorNoData (11) simply means zero recorded steps for that interval.
                    let nsError = error as NSError
                    if nsError.domain == HKErrorDomain && nsError.code == HKError.Code.errorNoData.rawValue {
                        continuation.resume(returning: 0)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                let steps = Int((result?.sumQuantity()?.doubleValue(for: .count()) ?? 0).rounded())
                continuation.resume(returning: max(0, steps))
            }
            store.execute(query)
        }
    }

    func fetchRecentSteps(days: Int = 7, endingOn referenceDate: Date = Date()) async throws -> [String: Int] {
        guard let store,
              let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            return [:]
        }
        let calendar = HealthDate.calendar
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate)) ?? referenceDate
        let start = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: calendar.startOfDay(for: referenceDate)) ?? referenceDate
        let predicate = HKQuery.predicateForSamples(withStart: start, end: endOfToday, options: .strictStartDate)
        let interval = DateComponents(day: 1)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: stepType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: start,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var result: [String: Int] = [:]
                collection?.enumerateStatistics(from: start, to: referenceDate) { stats, _ in
                    let key = HealthDate.dayKey(from: stats.startDate, calendar: calendar)
                    let value = Int((stats.sumQuantity()?.doubleValue(for: .count()) ?? 0).rounded())
                    result[key] = max(0, value)
                }
                continuation.resume(returning: result)
            }
            store.execute(query)
        }
    }
}
