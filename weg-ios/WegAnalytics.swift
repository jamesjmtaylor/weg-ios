//
//  WegAnalytics.swift
//  weg-ios
//
//  Created by James Taylor on 2/10/19.
//  Copyright © 2019 James JM Taylor. All rights reserved.
//

import FirebaseAnalytics

enum WEGAnalytics {
    static func viewItemList(category: String) {
        Analytics.logEvent("view_item_list", parameters: ["item_category": category])
    }

    static func viewItem(name: String, category: String) {
        Analytics.logEvent(
            "view_item",
            parameters: ["item_name": name, "item_category": category]
        )
    }

    static func search(query: String, resultCount: Int) {
        Analytics.logEvent(
            "search",
            parameters: ["search_term": query, "number_of_results": resultCount]
        )
    }

    static func quizCompleted(score: Int, difficulty: String) {
        Analytics.logEvent(
            "post_score",
            parameters: ["score": score, "level": difficulty]
        )
    }
}
