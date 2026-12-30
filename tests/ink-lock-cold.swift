// Synthetic Catalyst probe. No application data is read. The temporary host
// supplies the same in-memory settings and job wait hook as canvas-edit.
import Foundation
import PencilKit
import UIKit

final class EditPreferences {
    static let shared=EditPreferences()
    var values:[String:Any]=["checkedBuild":"edit"]
    func set(_ value:Any,forKey key:String) {values[key]=value}
    func register(defaults:[String:Any]) {values.merge(defaults){a,_ in a}}
    func double(forKey key:String)->Double {values[key] as? Double ?? 0}
    func string(forKey key:String)->String? {values[key] as? String}
    func bool(forKey key:String)->Bool {values[key] as? Bool ?? false}
}

@main struct ColdLockProbe {
    struct OldSource: Encodable { let time: Int64, seed: UInt32 }
    struct OldBinding: Encodable { let fragment: Fragment, paths: [OldSource] }

    @MainActor static func main() async {
        do {
            guard let root=ProcessInfo.processInfo.environment["EDIT_PROBE_ROOT"],
                  try Assets.userFolder().path==root+"/PhysicsInk" else {throw InkError.problem("Not isolated")}
            if #available(iOS 27.0,macCatalyst 27.0,*) {try await run()}
            else {print("SKIP native path UUIDs need a current PencilKit runtime")}
        } catch {print("FAIL",error.localizedDescription);exit(1)}
    }

    @available(iOS 27.0,macCatalyst 27.0,*)
    @MainActor static func run() async throws {
        var failures=[String]()
        func check(_ value: Bool,_ name: String) {
            print(value ? "PASS":"FAIL",name)
            fflush(stdout)
            if !value {failures.append(name)}
        }
        func write(_ b: BoardSession,_ strokes: [PKStroke]) {
            let p=b.paper
            p.canvasViewDidBeginUsingTool(p.canvas)
            p.canvas.drawing=PKDrawing(strokes:strokes)
            p.canvasViewDrawingDidChange(p.canvas)
            p.canvasViewDidEndUsingTool(p.canvas)
        }
        func wait(_ b: BoardSession) async throws {
            await b.testWait()
            guard !b.pending,b.errorMessage==nil else {throw InkError.problem(b.errorMessage ?? "still pending")}
            b.paper.save()
        }
        let board=BoardSession()
        board.paper.configureGrid(enabled:true)
        board.cellMode = .physics
        board.connect()
        let stroke=PenFixture.gridSample().strokes[0]
        write(board,[stroke])
        try await wait(board)
        guard var corrected=board.page.parts.first,corrected.value=="v" else {throw InkError.problem("Missing original v")}
        corrected.kind = .formula
        corrected.latex="P"
        corrected.text=""
        corrected.note=""
        board.correct(corrected)
        try await wait(board)
        let id=board.paper.pageID
        let file=try Assets.userFolder().appendingPathComponent("fixed-"+id+".json")
        let modern=try Data(contentsOf:file)
        let saved=try LockedInk.readValidated(file:file).current
        guard saved.count==1,saved[0].fragment.value=="P",saved[0].paths.first?.uuid != nil else {
            throw InkError.problem("Correction not saved")
        }
        let old=try JSONEncoder().encode(saved.map {
            OldBinding(fragment:$0.fragment,paths:$0.paths.map{OldSource(time:$0.time,seed:$0.seed)})
        })
        board.interrupt()

        func result(_ b: BoardSession,_ label: String)throws {
            let ink=try LockedInk.readValidated(file:file).current
            let kept=b.page.parts==[corrected] && ink.map(\.fragment)==[corrected]
            print("CHECK",label,"visible",b.page.parts.map(\.value),"disk",ink.map{$0.fragment.value})
            check(kept,label+" preserves P, ID, shape, position and the saved lock")
        }
        for (label,data,early) in [("after first render",old,false),("before first render",old,true),
                                   ("modern control",modern,true)] {
            try data.write(to:file,options:.atomic)
            let reopened=BoardSession()
            reopened.connect()
            if early {
                check(reopened.waiting && !reopened.checking,label+" has not started OCR")
            } else {try await wait(reopened)}
            // No await between connect, erasure and undo. The first queued
            // recognition cannot have canonicalized the saved source yet.
            reopened.select(.eraser)
            write(reopened,[])
            check(try LockedInk.readValidated(file:file).current.isEmpty,label+" writes an empty current page")
            reopened.paper.undo()
            try await wait(reopened)
            try result(reopened,label)
            reopened.paper.redo()
            try await wait(reopened)
            check(try reopened.page.empty && LockedInk.readValidated(file:file).current.isEmpty,
                  label+" redo removes the restored glyph")
            reopened.paper.undo()
            try await wait(reopened)
            try result(reopened,label+" second undo")
            reopened.interrupt()
            let another=BoardSession()
            another.connect()
            try await wait(another)
            try result(another,label+" cold reopen")
            another.interrupt()
        }
        // A fresh stroke may be examined before the old one returns.
        // Keep unresolved history available without stealing another path.
        try old.write(to:file,options:.atomic)
        let intervening=BoardSession()
        intervening.connect()
        intervening.select(.eraser)
        write(intervening,[])
        intervening.select(.writing)
        let later=PKStrokePath(controlPoints:Array(stroke.path),
            creationDate:stroke.path.creationDate.addingTimeInterval(60))
        let rewritten=PKStroke(ink:stroke.ink,path:later,randomSeed:stroke.randomSeed)
        write(intervening,[rewritten])
        try await wait(intervening)
        check(intervening.page.parts.first?.value=="v" && intervening.page.parts.first?.id != corrected.id,
              "writing in the erased position does not inherit P")
        intervening.paper.undo()
        try await wait(intervening)
        intervening.paper.undo()
        try await wait(intervening)
        try result(intervening,"undo after an unrelated stroke")
        intervening.interrupt()

        try old.write(to:file,options:.atomic)
        var disputed=try LockedInk.readValidated(file:file)
        disputed.clear()
        let twinPath=PKStrokePath(controlPoints:Array(stroke.path),creationDate:stroke.path.creationDate)
        let twin=PKStroke(ink:stroke.ink,path:twinPath,randomSeed:stroke.randomSeed)
        let size=board.paper.size
        let originalImage=try board.paper.snapshot()
        for paths in [[stroke,twin],[stroke]] {
            let map=StrokeMap(drawing:PKDrawing(strokes:paths),size:size)
            _=disputed.remaining(originalImage,strokes:map)
            check(disputed.current.isEmpty,"ambiguous history stays unbound with \(paths.count) candidates left")
        }
        // Exercise real page switches with the production pause still in
        // place. Erase the corrected letter, optionally keeping a neighbour.
        let turns=BoardSession()
        turns.connect()
        try await wait(turns)
        turns.learnLocally=false
        for (label,slow,near,removeFirst) in [
            ("adaptive",false,false,true),("fixed delay",true,false,true),
            ("keep neighbour",false,true,true),("remove neighbour",false,true,false)
        ] {
            turns.select(.writing)
            turns.paper.addPage()
            turns.cellMode = .auto
            turns.adaptive=true
            var strokes=[stroke]
            if near {
                var neighbour=rewritten
                neighbour.transform = .init(translationX:156,y:0)
                strokes.append(neighbour)
            }
            write(turns,strokes)
            try await wait(turns)
            guard var letter=turns.page.parts.first,turns.page.parts.count==strokes.count else {
                throw InkError.problem("Missing letters in "+label)
            }
            letter.kind = .formula
            letter.latex="P"
            letter.text=""
            letter.note=""
            turns.correct(letter)
            try await wait(turns)
            let expected=turns.page.parts
            let savedIndex=turns.paper.index
            let url=try Assets.userFolder().appendingPathComponent("fixed-"+turns.paper.pageID+".json")
            let records=try LockedInk.readValidated(file:url).current
            let serialized=try JSONEncoder().encode(records.map {
                OldBinding(fragment:$0.fragment,paths:$0.paths.map{OldSource(time:$0.time,seed:$0.seed)})
            })
            turns.paper.addPage()
            try serialized.write(to:url,options:.atomic)
            if slow {turns.adaptive=false;turns.delay=1.5}
            turns.paper.go(savedIndex)
            let start=ProcessInfo.processInfo.systemUptime
            try await Task.sleep(nanoseconds:slow ? 750_000_000:160_000_000)
            let elapsed=ProcessInfo.processInfo.systemUptime-start
            print("TIMING",label,elapsed,"delay",turns.effectiveDelay)
            check(turns.waiting && !turns.checking,label+" page return still waiting")
            turns.select(.eraser)
            let index=removeFirst ? 0:1
            var kept=expected
            kept.remove(at:index)
            var rest=turns.paper.canvas.drawing.strokes
            rest.remove(at:index)
            write(turns,rest)
            try await wait(turns)
            check(turns.page.parts==kept,label+" erases only selected glyph")
            turns.paper.undo()
            try await wait(turns)
            let disk=try LockedInk.readValidated(file:url).current
            check(turns.page.parts==expected && disk.count==expected.count &&
                  disk.allSatisfy{expected.contains($0.fragment) && $0.paths.allSatisfy{$0.uuid != nil}},
                  label+" restores corrected P and every ID on screen and disk")
            turns.paper.addPage()
            turns.paper.go(savedIndex)
            try await wait(turns)
            check(turns.page.parts==expected,label+" survives another page switch")
        }
        turns.interrupt()
        guard failures.isEmpty else {throw InkError.problem(failures.joined(separator:", "))}
    }
}
