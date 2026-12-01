package getsvc

// Probes for "a deleted object comes back": container-level GET/HEAD selection
// and V2 split assembly fallback when a link object is already removed.

import (
	"context"
	"errors"
	"io"
	"sync"
	"testing"

	"github.com/nspcc-dev/neofs-node/pkg/services/object/util"
	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	cidtest "github.com/nspcc-dev/neofs-sdk-go/container/id/test"
	"github.com/nspcc-dev/neofs-sdk-go/netmap"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	oid "github.com/nspcc-dev/neofs-sdk-go/object/id"
	oidtest "github.com/nspcc-dev/neofs-sdk-go/object/id/test"
	"github.com/stretchr/testify/require"
	"go.uber.org/zap"
)

type probeCountingClient struct {
	*testClient
	mu    sync.Mutex
	calls []oid.Address
}

func newProbeCountingClient() *probeCountingClient {
	return &probeCountingClient{testClient: newTestClient()}
}

func (c *probeCountingClient) getObject(exec *execCtx) (*object.Object, io.ReadCloser, error) {
	c.mu.Lock()
	c.calls = append(c.calls, exec.address())
	c.mu.Unlock()
	return c.testClient.getObject(exec)
}

func (c *probeCountingClient) countFor(addr oid.Address) int {
	c.mu.Lock()
	defer c.mu.Unlock()
	n := 0
	for _, a := range c.calls {
		if a == addr {
			n++
		}
	}
	return n
}

func (c *probeCountingClient) totalCalls() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return len(c.calls)
}

func (c *probeCountingClient) resetCalls() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.calls = nil
}

type probeClientCache struct {
	clients map[string]getClient
}

func (c *probeClientCache) get(_ context.Context, info netmap.NodeInfo) (getClient, error) {
	v, ok := c.clients[string(info.PublicKey())]
	if !ok {
		return nil, errors.New("could not construct client")
	}
	return v, nil
}

func newProbeGetService(t *testing.T, vectors map[oid.Address][][]netmap.NodeInfo, clients map[string]getClient, maxObjSize uint64) *Service {
	t.Helper()
	storage := newTestStorage()
	svc := &Service{cfg: new(cfg)}
	svc.log = zap.NewNop()
	svc.localStorage = storage
	svc.localObjects = storage
	svc.neoFSNet = &testNeoFS{vectors: vectors}
	svc.clientCache = &probeClientCache{clients: clients}
	if maxObjSize > 0 {
		svc.maxObjectSizeSrc = testMaxObjectSize(maxObjSize)
	}
	return svc
}

// Container-level reads stop at the first remote answer that is not
// "not found": with [object, AlreadyRemoved] GET succeeds; with [AlreadyRemoved,
// object] GET fails with ErrObjectAlreadyRemoved; and when node 0 returns
// ErrNodeUnderMaintenance while node 1 holds the object, both HEAD and GET
// fail immediately with ErrNodeUnderMaintenance and node 1 is never asked.
func TestProbe_ReadStopsAtNodeInMaintenance(t *testing.T) {
	ctx := context.Background()
	cnr := cidtest.ID()
	addr := oid.NewAddress(cnr, oidtest.ID())
	payload := []byte("probe-payload-a4-2")
	obj := generateObject(addr, nil, payload)

	setupTwoNodes := func(t *testing.T) (*Service, *probeCountingClient, *probeCountingClient) {
		t.Helper()
		ns, as := testNodeMatrix(t, []int{2})
		c0 := newProbeCountingClient()
		c1 := newProbeCountingClient()
		svc := newProbeGetService(t,
			map[oid.Address][][]netmap.NodeInfo{addr: ns},
			map[string]getClient{as[0][0]: c0, as[0][1]: c1},
			0,
		)
		return svc, c0, c1
	}

	t.Run("node0_object_node1_already_removed", func(t *testing.T) {
		svc, c0, c1 := setupTwoNodes(t)
		c0.addResult(addr, obj, nil)
		c1.addResult(addr, nil, apistatus.ErrObjectAlreadyRemoved)

		w := NewSimpleObjectWriter()
		var prm Prm
		prm.SetObjectWriter(w)
		prm.WithAddress(addr)
		prm.common = new(util.CommonPrm).WithLocalOnly(false)

		err := svc.Get(ctx, prm)
		t.Logf("[node0=obj, node1=AlreadyRemoved]: GET err=%v, node0Calls=%d, node1Calls=%d",
			err, c0.totalCalls(), c1.totalCalls())

		require.NoError(t, err, "GET succeeds from node 0 without checking node 1")
		require.Equal(t, payload, w.Object().Payload())
		require.Equal(t, 1, c0.totalCalls())
		require.Equal(t, 0, c1.totalCalls(), "node 1 is never asked")
	})

	t.Run("node0_already_removed_node1_object", func(t *testing.T) {
		svc, c0, c1 := setupTwoNodes(t)
		c0.addResult(addr, nil, apistatus.ErrObjectAlreadyRemoved)
		c1.addResult(addr, obj, nil)

		w := NewSimpleObjectWriter()
		var prm Prm
		prm.SetObjectWriter(w)
		prm.WithAddress(addr)
		prm.common = new(util.CommonPrm).WithLocalOnly(false)

		err := svc.Get(ctx, prm)
		t.Logf("[node0=AlreadyRemoved, node1=obj]: GET err=%v, node0Calls=%d, node1Calls=%d",
			err, c0.totalCalls(), c1.totalCalls())

		require.ErrorIs(t, err, apistatus.ErrObjectAlreadyRemoved, "GET stops at node 0's AlreadyRemoved")
		require.Equal(t, 1, c0.totalCalls())
		require.Equal(t, 0, c1.totalCalls(), "node 1 is never asked")
	})

	t.Run("node0_under_maintenance_node1_object", func(t *testing.T) {
		svc, c0, c1 := setupTwoNodes(t)
		c0.addResult(addr, nil, apistatus.ErrNodeUnderMaintenance)
		c1.addResult(addr, obj, nil)

		headW := NewSimpleObjectWriter()
		var headPrm HeadPrm
		headPrm.SetHeaderWriter(headW)
		headPrm.WithAddress(addr)
		headPrm.common = new(util.CommonPrm).WithLocalOnly(false)

		headErr := svc.Head(ctx, headPrm)
		headC0, headC1 := c0.totalCalls(), c1.totalCalls()
		t.Logf("[node0=Maintenance, node1=obj]: HEAD err=%v, node0Calls=%d, node1Calls=%d",
			headErr, headC0, headC1)

		require.ErrorIs(t, headErr, apistatus.ErrNodeUnderMaintenance, "HEAD fails with maintenance error from node 0")
		require.Equal(t, 1, headC0)
		require.Equal(t, 0, headC1, "HEAD never asks node 1")

		c0.resetCalls()
		c1.resetCalls()

		getW := NewSimpleObjectWriter()
		var getPrm Prm
		getPrm.SetObjectWriter(getW)
		getPrm.WithAddress(addr)
		getPrm.common = new(util.CommonPrm).WithLocalOnly(false)

		getErr := svc.Get(ctx, getPrm)
		getC0, getC1 := c0.totalCalls(), c1.totalCalls()
		t.Logf("[node0=Maintenance, node1=obj]: GET err=%v, node0Calls=%d, node1Calls=%d",
			getErr, getC0, getC1)

		require.ErrorIs(t, getErr, apistatus.ErrNodeUnderMaintenance, "GET fails with maintenance error from node 0")
		require.Equal(t, 1, getC0)
		require.Equal(t, 0, getC1, "GET never asks node 1")
	})
}
