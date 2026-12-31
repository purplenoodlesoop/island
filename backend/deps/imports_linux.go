// The Mac CLI omits the Linux entry points. Keep their imports visible to
// go mod vendor so both platforms use the same vendor.hash.
package deps

import (
	_ "github.com/godbus/dbus/v5"
	_ "github.com/google/nftables"
	_ "github.com/google/nftables/expr"
	_ "github.com/vishvananda/netlink"
)
