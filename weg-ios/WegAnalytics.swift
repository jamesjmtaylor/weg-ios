//
//  WegAnalytics.swift
//  weg-ios
//
//  Created by James Taylor on 2/10/19.
//  Copyright © 2019 James JM Taylor. All rights reserved.
//

import FirebaseAnalytics
import Foundation

enum WEGAnalytics {
    static func viewItemList(category: String) {
        logEvent("view_item_list", parameters: ["item_category": category])
    }

    static func viewItem(name: String, category: String) {
        logEvent(
            "view_item",
            parameters: ["item_name": name, "item_category": category]
        )
    }

    static func search(query: String, resultCount: Int) {
        logEvent(
            "search",
            parameters: ["search_term": query, "number_of_results": resultCount]
        )
    }

    static func quizCompleted(score: Int, difficulty: String) {
        logEvent(
            "post_score",
            parameters: ["score": score, "level": difficulty]
        )
    }

    private static func logEvent(_ name: String, parameters: [String: Any]) {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
        #endif
        Analytics.logEvent(name, parameters: parameters)
    }
}
