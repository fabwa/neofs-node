package policer

// Probe for "a deleted object comes back" in the EC policer.
// Each test PASSES while the claimed behaviour is present on this commit.

import (
	"context"
	"slices"
	"strconv"
	"sync"
	"testing"
	"time"

	iec "github.com/nspcc-dev/neofs-node/internal/ec"
	"github.com/nspcc-dev/neofs-node/internal/testutil"
	objectcore "github.com/nspcc-dev/neofs-node/pkg/core/object"
	"github.com/nspcc-dev/neofs-node/pkg/services/replicator"
	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	neofscryptotest "github.com/nspcc-dev/neofs-sdk-go/crypto/test"
	"github.com/nspcc-dev/neofs-sdk-go/netmap"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	"github.com/stretchr/testify/require"
	"go.uber.org/zap"
)

// After the tombstone expired everywhere, local node (nodes[0]) holds part 0
// of an EC 2/1 object, nodes[1] holds part 1, and nodes[2] answers 404 (having
// deleted part 2 while the tombstone lived). Running the policer on local part 0
// reads parts 0 and 1, decodes missing part 2, forms a new part object identical to
// the original part 2, and issues a replication task targeting nodes[2] first.
func TestProbe_ECPolicerRebuildsDeletedObject(t *testing.T) {
	rule := iec.Rule{DataPartNum: 2, ParityPartNum: 1}
	parent, ecChain := generateECChain(t, 4<<10, []iec.Rule{rule})
	parts := ecChain[0]
	parentAddr := parent.Address()
	parentOID := parentAddr.Object()

	nodes := testutil.Nodes(3)

	localObj := objectcore.AddressWithAttributes{
		Address: parts[0].Address(),
		Type:    object.TypeRegular,
		Attributes: []string{
			"0", "0", string(parentOID[:]),
			strconv.FormatUint(parts[0].PayloadSize(), 10),
		},
	}

	localNode := newTestLocalNode()
	localNode.setECPartResult(t, parts[0])

	mockNet := newECMockNetwork(t, []iec.Rule{rule}, localObj, nodes, 0)

	conns := newMockAPIConnections()
	// nodes[1] holds part 1 (and returns 404 for part 2).
	conns.setHeadResult(nodes[1], parentAddr, parts[1], nil)
	conns.setRangeResult(nodes[1], parentAddr, 0, 1, parts[1].Payload(), nil)
	conns.setRangeResult(nodes[1], parentAddr, 0, 2, nil, apistatus.ErrObjectNotFound)
	// nodes[2] deleted part 2 while the tombstone lived and now answers 404.
	conns.setHeadResult(nodes[2], parentAddr, object.Object{}, apistatus.ErrObjectNotFound)
	conns.setRangeResult(nodes[2], parentAddr, 0, 2, nil, apistatus.ErrObjectNotFound)

	r := newTestReplicator(t)
	r.success = true

	var (
		mu             sync.Mutex
		replicatedObjs []object.Object
		replicatedTo   [][]netmap.NodeInfo
	)
	r.onTask = func(task replicator.Task, _ []netmap.NodeInfo) {
		require.NotNil(t, task.Object(), "recreation task must carry newly formed part object")
		obj := *task.Object()
		obj.SetPayload(slices.Clone(obj.Payload()))
		mu.Lock()
		replicatedObjs = append(replicatedObjs, obj)
		replicatedTo = append(replicatedTo, slices.Clone(task.Nodes()))
		mu.Unlock()
	}

	l, lb := testutil.NewBufferedLogger(t, zap.DebugLevel)
	p := New(neofscryptotest.Signer(),
		WithNetwork(mockNet),
		WithLogger(l),
		WithHeadTimeout(time.Second),
		WithMetrics(&mockMetrics{}),
	)
	p.localStorage = localNode
	p.apiConns = conns
	p.replicator = r

	p.processObject(context.Background(), localObj)

	lb.AssertContainsMsg(zap.InfoLevel, "restoring EC rule by survived EC parts")
	lb.AssertContainsMsg(zap.InfoLevel, "EC part successfully recreated")

	mu.Lock()
	defer mu.Unlock()
	require.Len(t, replicatedObjs, 1, "policer must issue a replication task for the rebuilt missing part")
	require.Equal(t, parts[2], replicatedObjs[0], "rebuilt part object must match original deleted part 2")
	require.Equal(t, []netmap.NodeInfo{nodes[2], nodes[0], nodes[1]}, replicatedTo[0],
		"first replication target must be the 404 third node (nodes[2])")
	require.Empty(t, localNode.deletedObjects())

	t.Logf(": rebuilt part 2 from k=2 surviving parts (partID=%s, payloadLen=%d, matchesOriginal=%v, primaryTarget=nodes[2])",
		replicatedObjs[0].GetID(), len(replicatedObjs[0].Payload()),
		slices.Equal(parts[2].Payload(), replicatedObjs[0].Payload()))
}
