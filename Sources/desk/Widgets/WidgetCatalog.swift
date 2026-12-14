/// The built-in widget types. Adding a widget means adding its descriptor here.
@MainActor
enum WidgetCatalog {
    static func registerAll(in registry: WidgetRegistry) {
        registry.register(TerminalWidgetController.descriptor)
        registry.register(ClockWidgetController.descriptor)
        registry.register(ScratchpadWidgetController.descriptor)
        registry.register(SystemMonitorWidgetController.descriptor)
        registry.register(LauncherWidgetController.descriptor)
        registry.register(DevicesWidgetController.descriptor)
        registry.register(WebChatWidgetController.descriptor)
        registry.register(SpotifyWidgetController.descriptor)
        registry.register(MediaWidgetController.descriptor)
    }
}
