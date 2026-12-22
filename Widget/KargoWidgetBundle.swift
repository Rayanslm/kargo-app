import WidgetKit
import SwiftUI

@main
struct KargoWidgetBundle: WidgetBundle {
    var body: some Widget {
        KargoWidget()
        KargoLiveActivity()
    }
}
