//
//  PolishTests.swift
//  WingDeckTests
//

import Testing
@testable import WingDeck

struct DeckPageNavigationTests {
    @Test func nachbarnOhneUmlauf() {
        #expect(DeckPage.system.moved(by: 1) == .actions)
        #expect(DeckPage.system.moved(by: -1) == .system)
        #expect(DeckPage.allCases.last?.moved(by: 1) == DeckPage.allCases.last)
    }

    @Test func seiteAusNummer() {
        #expect(DeckPage(number: 1) == .system)
        #expect(DeckPage(number: DeckPage.allCases.count) == DeckPage.allCases.last)
        #expect(DeckPage(number: 0) == nil)
        #expect(DeckPage(number: 99) == nil)
    }
}

struct SwipeDetectorTests {
    @Test func horizontalesWischenLoestEinmalAus() {
        var detector = SwipeDetector(threshold: 60)
        detector.begin()
        #expect(detector.add(dx: -30, dy: 2) == nil)
        #expect(detector.add(dx: -40, dy: 3) == 1)   // nach links wischen = nächste Seite
        #expect(detector.add(dx: -80, dy: 0) == nil) // pro Geste nur einmal
        detector.begin()
        #expect(detector.add(dx: 70, dy: 0) == -1)
    }

    @Test func vertikalesScrollenIgnoriert() {
        var detector = SwipeDetector(threshold: 60)
        detector.begin()
        #expect(detector.add(dx: 50, dy: 80) == nil)
        #expect(detector.add(dx: 30, dy: 90) == nil)
    }
}

struct DragSwipeTests {
    @Test func einFingerWischen() {
        #expect(SwipeDetector.step(forDrag: -120, height: 10) == 1)
        #expect(SwipeDetector.step(forDrag: 120, height: -20) == -1)
        #expect(SwipeDetector.step(forDrag: -50, height: 0) == nil)    // zu kurz
        #expect(SwipeDetector.step(forDrag: -120, height: 90) == nil)  // eher vertikal
    }
}
