-keepclasseswithmembernames class org.purplenoodlesoop.island.island_tunnel.Island {
    native <methods>;
}
# Island binds WireGuard's sockets to the network it chooses (Underlay.kt), and
# GoBackend keeps its tunnel handle and socket getters private: read by name.
-keepclassmembers class com.wireguard.android.backend.GoBackend {
    private int currentTunnelHandle;
    private static native int wgGetSocketV4(int);
    private static native int wgGetSocketV6(int);
}
