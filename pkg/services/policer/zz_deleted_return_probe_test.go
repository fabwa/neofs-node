package policer

// Probes for "a deleted object comes back": what a node that still has a copy
// of a deleted object does when its policer reaches it. Each test passes while
// the behaviour is present.

import (
	"slices"
	"testing"

	islices "github.com/nspcc-dev/neofs-node/internal/slices"
	"github.com/nspcc-dev/neofs-node/internal/testutil"
	objectcore "github.com/nspcc-dev/neofs-node/pkg/core/object"
	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	cidtest "github.com/nspcc-dev/neofs-sdk-go/container/id/test"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	oid "github.com/nspcc-dev/neofs-sdk-go/object/id"
	oidtest "github.com/nspcc-dev/neofs-sdk-go/object/id/test"
	"go.uber.org/zap"
)

func TestProbe_PolicerStaleCopy(t *testing.T) {
	const rep = 2
	nodes := testutil.Nodes(4) // REP 2 over four container nodes
	addr := oid.NewAddress(cidtest.ID(), oidtest.ID())
	localObj := objectcore.AddressWithAttributes{Address: addr, Type: object.TypeRegular, Attributes: make([]string, 4)}

	allRemoved := islices.RepeatElement(len(nodes), error(apistatus.ErrObjectAlreadyRemoved))
	all404 := islices.RepeatElement(len(nodes), error(apistatus.ErrObjectNotFound))

	t.Run("tombstone alive on every peer", func(t *testing.T) {
		t.Run("local node in the container", func(t *testing.T) {
			// Every peer says "already removed". The copy is kept, nothing
			// is fetched, nothing is deleted. Shortage is 1 with no candidate.
			lb := testRepCheck(t, rep, localObj, nodes, 0, true, allRemoved, 1, false, nil)
			lb.AssertContains(testutil.LogEntry{
				Level: zap.ErrorLevel, Message: "receive object header to check policy compliance",
				Fields: map[string]any{"component": "Object Policer", "object": addr.String(),
					"error": apistatus.ErrObjectAlreadyRemoved.Error()},
			})
		})
		t.Run("local node no longer in the container", func(t *testing.T) {
			lb := testRepCheck(t, rep, localObj, nodes, -1, true, allRemoved, rep, false, nil)
			lb.AssertContains(testutil.LogEntry{
				Level: zap.InfoLevel, Message: "node outside the container, but nobody stores the object, holding the replica...",
				Fields: map[string]any{"component": "Object Policer", "object": addr.String()},
			})
		})
	})

	t.Run("one container node missed the tombstone", func(t *testing.T) {
		// nodes[1] answers "already removed", nodes[2] and nodes[3] have
		// neither the object nor the tombstone (down during the delete, or new
		// in the container): the deleted object is copied to one of them
		// while the tombstone is still alive elsewhere.
		errs := slices.Clone(all404)
		errs[1] = apistatus.ErrObjectAlreadyRemoved
		testRepCheck(t, rep, localObj, nodes, 0, true, errs, 1, false, nodes[2:])
	})

	t.Run("tombstone expired everywhere", func(t *testing.T) {
		t.Run("local node in the container", func(t *testing.T) {
			testRepCheck(t, rep, localObj, nodes, 0, true, all404, 1, false, nodes[1:])
		})
		t.Run("local node no longer in the container", func(t *testing.T) {
			// The object is handed to the container's nodes, and only then
			// is the local copy given up.
			testRepCheck(t, rep, localObj, nodes, -1, true, all404, rep, true, nodes)
		})
	})
}
