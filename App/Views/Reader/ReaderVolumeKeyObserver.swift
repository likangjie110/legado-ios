import AVFoundation
import Foundation
import LegadoCore

/// 音量键翻页观察器（引用类型，SwiftUI 用 `@State` 留住引用）。
/// 用 KVO 观察 `AVAudioSession.outputVolume`（版本安全，不依赖 iOS 16.4 的新通知符号），
/// 把连续音量变化离散化为上下事件，交给 `VolumePageTurner` 防抖后回调方向。
final class VolumeKeyObserver {
    var onDirection: ((VolumeTurnDirection) -> Void)?
    private let turner = VolumePageTurner()
    private var observation: NSKeyValueObservation?
    private var lastVolume: Float = AVAudioSession.sharedInstance().outputVolume

    var isEnabled = false {
        didSet { turner.isEnabled = isEnabled }
    }

    func start() {
        lastVolume = AVAudioSession.sharedInstance().outputVolume
        turner.isEnabled = isEnabled
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume) { [weak self] session, _ in
            DispatchQueue.main.async { self?.volumeChanged(session.outputVolume) }
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
    }

    private func volumeChanged(_ current: Float) {
        guard isEnabled else { return }
        let delta = current - lastVolume
        guard abs(delta) >= 0.02 else { return }
        lastVolume = current
        if let dir = turner.onVolumeChange(isUp: delta > 0) {
            onDirection?(dir)
        }
    }
}
