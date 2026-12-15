import Foundation
import LedgerCore

import Combine

final class RuleHistory:ObservableObject {
    static let shared=RuleHistory()
    private static let key="rules.recent"
    @Published private var trace=UserDefaults.standard.data(forKey:key).flatMap{try? JSONDecoder().decode(RuleTrace.self,from:$0)} ?? RuleTrace()

    var events:[RuleEvent] {trace.events.filter{$0.time >= Date().timeIntervalSince1970-8*86400}}
    func record(_ radio:RuleEvent.Radio,_ result:RuleEvent.Result) {
        trace.record(radio,result)
        persist()
    }
    func remove(_ report:Report) {
        trace.remove(start:report.start,end:report.end)
        persist()
    }
    private func persist() {
        if let data=try? JSONEncoder().encode(trace) {UserDefaults.standard.set(data,forKey:Self.key)}
    }
}
