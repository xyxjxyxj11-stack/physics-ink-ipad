import SwiftUI
import UIKit
import CoreMedia
import CoreImage
import ImageIO
#if compiler(>=6.4) && canImport(ScreenCaptureKit) && !targetEnvironment(macCatalyst)
import ScreenCaptureKit
#endif

struct ScreenPosition: Equatable {
    var app:CGRect = .zero
    var display:CGRect = .zero
}
struct TrackWindow:UIViewRepresentable {
    var onUpdate:(ScreenPosition)->Void
    final class Probe:UIView {
        var last=ScreenPosition()
        var changed:((ScreenPosition)->Void)?
        func measure(){
            guard let w=window,let scene=w.windowScene else {return}
            let base=scene.screen.coordinateSpace
            let r=w.convert(w.bounds,to:base)
            let info=ScreenPosition(app:r,display:base.bounds)
            guard last != info else {return}
            last=info
            DispatchQueue.main.async { [weak self] in self?.changed?(info) }
        }
        override func didMoveToWindow() {super.didMoveToWindow();measure()}
        override func layoutSubviews(){super.layoutSubviews();measure()}
    }
    func makeUIView(context:Context)->Probe {
        let p=Probe();p.changed=onUpdate;p.isUserInteractionEnabled=false;return p
    }
    func updateUIView(_ v:Probe,context:Context){v.changed=onUpdate;v.measure()}
}

#if compiler(>=6.4) && canImport(ScreenCaptureKit) && !targetEnvironment(macCatalyst)
@available(iOS 27.0, *)
private final class FrameOutput:NSObject,SCStreamOutput, @unchecked Sendable {
    let queue=DispatchQueue(label:"ink.display.sample",qos:.userInitiated)
    let region:SplitArea
    let deliver:@Sendable (Gray)->Void
    let mismatch:@Sendable ()->Void
    let ci=CIContext(options:[.cacheIntermediates:false])
    private var last=0.0, reported=false
    private var signature:InkSignature?
    private var scheduled=false
    private var latest:CMSampleBuffer?
    init(region:SplitArea,deliver:@escaping @Sendable (Gray)->Void,mismatch:@escaping @Sendable ()->Void){
        self.region=region;self.deliver=deliver;self.mismatch=mismatch
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer buf:CMSampleBuffer,of type:SCStreamOutputType){
        guard type == .screen,buf.isValid,buf.imageBuffer != nil else {return}
        // Never keep a queue of full-screen frames. A trailing sample ensures a short final stroke survives throttling.
        latest=buf
        if scheduled {return}
        let delay=max(0,0.20-(ProcessInfo.processInfo.systemUptime-last))
        scheduled=true
        queue.asyncAfter(deadline:.now()+delay) { [weak self] in self?.consume() }
    }
    private func consume(){
        scheduled=false
        guard let buf=latest else {return}
        latest=nil;last=ProcessInfo.processInfo.systemUptime
        autoreleasepool {
            guard let pixels=buf.imageBuffer else {return}
            var image=CIImage(cvPixelBuffer:pixels)
            if let dict=(CMSampleBufferGetSampleAttachmentsArray(buf,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]])?.first,
               let orientation=(dict[.videoOrientation] as? NSNumber)?.int32Value,orientation>=1,orientation<=8 {
                image=image.oriented(forExifOrientation:orientation)
            }
            guard var rect=region.pixelRect(in:image.extent.size) else {
                if !reported {reported=true;mismatch()}
                return
            }
            rect=rect.offsetBy(dx:image.extent.minX,dy:image.extent.minY)
            guard let part=ci.createCGImage(image.cropped(to:rect),from:rect),
                  let page=try? Gray(image:part,maxSide:2000),
                  let next=try? InkSignature(page),next.changed(from:signature)
            else {return}
            signature=next
            deliver(page)
        }
    }
}

@available(iOS 27.0, *)
private final class PickerDelegate:NSObject, SCContentSharingPickerObserver,SCStreamDelegate, @unchecked Sendable {
    var begin:((SCContentFilter)->Void)?
    var end:((String)->Void)?
    func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        DispatchQueue.main.async { [weak self] in self?.end?("已取消共享。") }
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?){
        DispatchQueue.main.async { [weak self] in self?.begin?(filter) }
    }
    func contentSharingPickerStartDidFailWithError(_ error:Error){
        DispatchQueue.main.async { [weak self] in self?.end?(error.localizedDescription) }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error){
        DispatchQueue.main.async { [weak self] in self?.end?("屏幕共享已结束。") }
    }
}

@available(iOS 27.0, *)
@MainActor private final class ScreenSession {
    let picker=SCContentSharingPicker.shared
    let delegate=PickerDelegate()
    var stream:SCStream?
    var receiver:FrameOutput?
    var closed=false
    func show(region:SplitArea,onImage:@escaping @MainActor(Gray)->Void,onStart:@escaping @MainActor()->Void,
              onStop:@escaping @MainActor(String)->Void) {
        guard picker.isAvailable else {onStop("设备限制了屏幕共享，可改用手写板或导入图片。");return}
        var cfg=SCContentSharingPickerConfiguration()
        cfg.showsCameraControl=false; cfg.showsMicrophoneControl=false
        picker.defaultConfiguration=cfg
        delegate.end={ [weak self] msg in
            guard let self,!closed else {return}
            onStop(msg)
        }
        delegate.begin={ [weak self] filter in
            guard let self,!closed,self.stream==nil else {return}
            // Only accept a full-display session chosen in Apple's picker.
            guard filter.style == .display else {onStop("需要在系统选择器中选择整个屏幕。");return}
            let c=SCStreamConfiguration()
            c.capturesAudio=false
            let s=SCStream(filter:filter,configuration:c,delegate:self.delegate)
            let out=FrameOutput(region:region,deliver:{ [weak self] page in
                Task { @MainActor in
                    guard let self,!self.closed else {return}
                    onImage(page)
                }
            },mismatch:{ [weak self] in
                Task { @MainActor in
                    guard let self,!self.closed else {return}
                    onStop("屏幕方向或比例变化，请重新并排后开始。")
                }
            })
            self.receiver=out; self.stream=s
            do {try s.addStreamOutput(out,type:.screen,sampleHandlerQueue:out.queue)}
            catch {onStop(error.localizedDescription);return}
            Task { @MainActor [weak self] in
                do {
                    try await s.startCapture()
                    guard let self,!self.closed else {try? await s.stopCapture();return}
                    onStart()
                } catch {if self?.closed==false {onStop(error.localizedDescription)}}
            }
        }
        picker.add(delegate);picker.isActive=true;picker.present()
    }
    func close() {
        if closed {return}
        closed=true;delegate.end=nil;delegate.begin=nil
        picker.remove(delegate);picker.isActive=false
        if let s=stream {
            if let o=receiver {try? s.removeStreamOutput(o,type:.screen)}
            Task {try? await s.stopCapture()}
        }
        stream=nil;receiver=nil
    }
}
#endif

@MainActor final class LiveSession:ObservableObject {
    @Published var active=false
    @Published var starting=false
    @Published var info=""
    var handle:AnyObject?
    var available:Bool {
        #if compiler(>=6.4) && canImport(ScreenCaptureKit) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.0,*) {return true}
        #endif
        return false
    }
    func start(_ region:SplitArea,callback:@escaping @MainActor(Gray)->Void) {
        guard !active && !starting else {return}
        #if compiler(>=6.4) && canImport(ScreenCaptureKit) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.0,*) {
            let session=ScreenSession()
            handle=session; starting=true;info="在系统面板中确认共享"
            session.show(region:region,onImage:callback,onStart:{ [weak self] in
                self?.active=true;self?.starting=false;self?.info="正在识别相邻的笔记区域"
            },onStop:{ [weak self] cause in self?.stop(cause) })
            return
        }
        #endif
        info="连续识别需要 iPadOS 27 和支持该版本的编译环境。"
    }
    func stop(_ note:String="已停止共享，结果留在本页。") {
        #if compiler(>=6.4) && canImport(ScreenCaptureKit) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.0,*) { (handle as? ScreenSession)?.close() }
        #endif
        handle=nil;starting=false;active=false;info=note
    }
}
