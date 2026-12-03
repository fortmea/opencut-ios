//
//  MiniCutViewController.swift
//  MiniCut
//
//  Created by Fredrik on 3/31/21.
//

import UIKit
import SpriteKit

class MiniCutViewController: UIViewController {
    private var didPresentScene = false

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // Present once the view has its real on-screen size. Mirror the (working)
        // Swift Playground setup: a scene sized to the view, aspectFill, and no
        // camera. The previous camera with setScale(view.frame.width) zoomed the
        // whole UI out by hundreds of times, leaving the screen essentially empty.
        guard !didPresentScene,
              let view = view as? SKView,
              view.bounds.width > 0, view.bounds.height > 0 else { return }
        didPresentScene = true

        let scene = MiniCutScene(size: view.bounds.size)
        scene.scaleMode = .aspectFill
        view.presentScene(scene)

        view.ignoresSiblingOrder = true
        view.showsFPS = true
        view.showsNodeCount = true
    }

    override var shouldAutorotate: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var prefersStatusBarHidden: Bool { true }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .phone {
            return .landscape
        } else {
            return .all
        }
    }
}
