package main

// Probe for : isMaintenance is only set via control command (startMaintenance)
// and is not restored from the network map at node startup.

import (
	"testing"

	"github.com/nspcc-dev/neofs-node/pkg/services/control"
	"github.com/nspcc-dev/neofs-sdk-go/netmap"
	"github.com/stretchr/testify/require"
	"go.uber.org/zap"
)

// On startup (initNetmapState -> updateLocalState -> handleLocalNodeInfoFromNetwork),
// if the local node's entry in the network map is already in MAINTENANCE, networkState
// records controlNetmapStatus=MAINTENANCE, but cfg.isMaintenance stays false. Because
// fsChainForObjects.LocalNodeUnderMaintenance() reads only cfg.isMaintenance, a node
// restarted while in MAINTENANCE answers Put/Delete/Head/Get/SearchV2 requests normally,
// and re-issuing SetNetmapStatus(MAINTENANCE) is a no-op since controlNetmapStatus already matches.
func TestProbe_MaintenanceNotRestoredAtStart(t *testing.T) {
	ns := newNetworkState(zap.NewNop(), 0)
	c := &cfg{
		internals: internals{
			log: zap.NewNop(),
		},
		cfgNetmap: cfgNetmap{
			state:         ns,
			needBootstrap: true,
		},
	}

	fsChain := newFSChainForObjects(nil, nil, ns, nil, &c.isMaintenance, nil)

	// Simulate startup loading the local node's netmap entry whose state is MAINTENANCE.
	var ni netmap.NodeInfo
	ni.SetMaintenance()
	c.handleLocalNodeInfoFromNetwork(&ni)

	require.Equal(t, control.NetmapStatus_MAINTENANCE, c.cfgNetmap.state.controlNetmapStatus(),
		"networkState records MAINTENANCE from netmap")
	require.False(t, c.isMaintenance.Load(),
		"cfg.isMaintenance is NOT restored from netmap NodeInfo")
	require.False(t, fsChain.LocalNodeUnderMaintenance(),
		"ObjectService sees LocalNodeUnderMaintenance()==false and answers object requests")

	// Even invoking SetNetmapStatus(MAINTENANCE) via control service is a no-op because
	// controlNetmapStatus already equals MAINTENANCE (netmap.go:430-434).
	require.NoError(t, c.SetNetmapStatus(control.NetmapStatus_MAINTENANCE))
	require.False(t, fsChain.LocalNodeUnderMaintenance(),
		"SetNetmapStatus(MAINTENANCE) is a no-op and still leaves isMaintenance==false")

	t.Logf("after startup with netmap state=MAINTENANCE: controlNetmapStatus=%v, isMaintenance=%v, LocalNodeUnderMaintenance=%v (SetNetmapStatus(MAINTENANCE) also leaves it %v)",
		c.cfgNetmap.state.controlNetmapStatus(), c.isMaintenance.Load(), fsChain.LocalNodeUnderMaintenance(), fsChain.LocalNodeUnderMaintenance())

	// Only startMaintenance() sets isMaintenance to true.
	c.startMaintenance()
	require.True(t, c.isMaintenance.Load())
	require.True(t, fsChain.LocalNodeUnderMaintenance())
	t.Logf("after explicit startMaintenance(): isMaintenance=%v, LocalNodeUnderMaintenance=%v",
		c.isMaintenance.Load(), fsChain.LocalNodeUnderMaintenance())
}
