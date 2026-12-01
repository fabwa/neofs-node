package putsvc

// Probes for "a deleted object comes back": distributed PUT placement behavior
// for tombstone broadcasts and regular object replication.

import (
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	oidtest "github.com/nspcc-dev/neofs-sdk-go/object/id/test"
	"github.com/stretchr/testify/require"
	"go.uber.org/zap"
)

// A tombstone broadcast sends to every node of a placement list in one
// concurrent round, and acknowledges success with nil as soon as the policy's
// minimum replica count is stored, regardless of which nodes failed (e.g. when
// the target's holders 0..3 fail and only nodes 4..5 succeed). If fewer than
// the minimum succeed (1 of 6 for REP 2), it returns an error matching
// apistatus.ErrIncomplete.
func TestProbe_DeleteAcknowledgedAtPolicyMinimum(t *testing.T) {
	const totalNodes = 6
	const repMin = 2

	runBroadcast := func(t *testing.T, succeedFrom int) (error, []int, bool) {
		t.Helper()
		cnrNodes := allocNodes([]uint{totalNodes})
		iter := placementIterator{
			log:      zap.NewNop(),
			neoFSNet: new(testNetwork),
		}

		idxByKey := make(map[string]int, totalNodes)
		for i, n := range cnrNodes[0] {
			idxByKey[string(n.PublicKey())] = i
		}

		var (
			entered  sync.WaitGroup
			allIn    = make(chan struct{})
			timedOut atomic.Bool
			mu       sync.Mutex
			calls    = make([]int, totalNodes)
		)
		entered.Add(totalNodes)
		go func() {
			entered.Wait()
			close(allIn)
		}()

		err := iter.iterateNodesForObject(oidtest.ID(), []uint{repMin}, cnrNodes, true, func(node nodeDesc) error {
			idx, ok := idxByKey[string(node.info.PublicKey())]
			require.True(t, ok)

			mu.Lock()
			calls[idx]++
			mu.Unlock()

			// Wait until all 6 nodes have been invoked to prove one concurrent round.
			entered.Done()
			select {
			case <-allIn:
			case <-time.After(2 * time.Second):
				timedOut.Store(true)
			}

			if idx < succeedFrom {
				return errors.New("node failed to store tombstone")
			}
			return nil
		})

		return err, calls, !timedOut.Load()
	}

	t.Run("minimum_met_nodes_4_5_succeed", func(t *testing.T) {
		err, calls, oneRound := runBroadcast(t, 4)
		t.Logf("broadcast 2/6 succeeded (nodes 0..3 fail, 4..5 ok): err=%v, calls=%v, oneRound=%v",
			err, calls, oneRound)
		require.NoError(t, err, "broadcast returns nil once policy minimum is stored")
		require.True(t, oneRound, "all 6 nodes must be attempted in one round")
		require.Equal(t, []int{1, 1, 1, 1, 1, 1}, calls, "every node attempted exactly once")
	})

	t.Run("below_minimum_only_node_5_succeeds", func(t *testing.T) {
		err, calls, oneRound := runBroadcast(t, 5)
		t.Logf("broadcast 1/6 succeeded (nodes 0..4 fail, 5 ok): err=%v, isErrIncomplete=%v, calls=%v, oneRound=%v",
			err, errors.Is(err, apistatus.ErrIncomplete), calls, oneRound)
		require.ErrorIs(t, err, apistatus.ErrIncomplete, "partial broadcast below minimum must return ErrIncomplete")
		require.True(t, oneRound, "all 6 nodes must be attempted in one round")
		require.Equal(t, []int{1, 1, 1, 1, 1, 1}, calls, "every node attempted exactly once")
	})
}
