package engine

// Probes for "a deleted object comes back". Each test PASSES while the
// behaviour it describes is present on the checked-out commit, and says so in
// its log. They are not meant to be merged as they are.

import (
	"context"
	"fmt"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	meta "github.com/nspcc-dev/neofs-node/pkg/local_object_storage/metabase"
	"github.com/nspcc-dev/neofs-node/pkg/local_object_storage/shard"
	"github.com/nspcc-dev/neofs-node/pkg/local_object_storage/shard/mode"
	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	cidtest "github.com/nspcc-dev/neofs-sdk-go/container/id/test"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	"github.com/stretchr/testify/require"
)

const probeGCInterval = 50 * time.Millisecond

// probeEngine returns an engine of n shards with a running GC and an epoch
// that the test moves by hand.
func probeEngine(t *testing.T, n int, es *asyncEpochState) *StorageEngine {
	e := New()
	dir := t.TempDir()
	registerEngineCleanup(t, e)
	for i := range n {
		_, err := e.AddShard(
			shard.WithBlobstor(newStorage(filepath.Join(dir, fmt.Sprintf("fstree%d", i)))),
			shard.WithMetaBaseOptions(
				meta.WithPath(filepath.Join(dir, fmt.Sprintf("metabase%d", i))),
				meta.WithPermissions(0700),
				meta.WithEpochState(es),
				meta.WithMaxBatchDelay(time.Microsecond),
			),
			shard.WithExpiredObjectsCallback(e.processExpiredObjects),
			shard.WithGCRemoverSleepInterval(probeGCInterval),
			shard.WithContainerPayments(containerPaymantsStub{}),
		)
		require.NoError(t, err)
	}
	require.NoError(t, e.Init())
	return e
}

func probeTombstone(target *object.Object, expEpoch uint64) *object.Object {
	tomb := generateObjectWithCID(target.GetContainerID())
	tomb.SetPayload(nil)
	tomb.SetAttributes(object.NewAttribute("__NEOFS__EXPIRATION_EPOCH", strconv.FormatUint(expEpoch, 10)))
	tomb.AssociateDeleted(target.GetID())
	return tomb
}

// holder returns the shard that has the object's bytes, and the others.
func probeHolder(t *testing.T, e *StorageEngine, obj *object.Object) (shardWrapper, []shardWrapper) {
	var (
		holder shardWrapper
		rest   []shardWrapper
	)
	for _, sh := range e.unsortedShards() {
		if _, err := sh.Get(obj.Address(), true); err == nil {
			require.Nil(t, holder.Shard, "object on more than one shard")
			holder = sh
		} else {
			rest = append(rest, sh)
		}
	}
	require.NotNil(t, holder.Shard, "object on no shard")
	return holder, rest
}

func probeExpire(es *asyncEpochState, e *StorageEngine, epochs int) {
	for range epochs {
		tickEpoch(es, e)
		// A shard takes one epoch event at a time and drops what comes
		// while it is busy.
		time.Sleep(2 * probeGCInterval)
	}
	time.Sleep(20 * probeGCInterval)
}

// The shard that holds the object cannot take the tombstone while the
// delete happens: put into read-only mode by the operator (a routine action),
// or by the engine after its error threshold. The delete is acknowledged. The
// shard is writable again well within the tombstone's lifetime, and nothing
// brings the tombstone to it.
func TestProbe_ShardReadOnlyDuringDelete(t *testing.T) {
	for _, m := range []mode.Mode{mode.ReadOnly, mode.DegradedReadOnly, mode.Degraded} {
		t.Run(m.String(), func(t *testing.T) {
			ctx := context.Background()
			es := &asyncEpochState{e: 10}
			e := probeEngine(t, 2, es)

			obj := generateObjectWithCID(cidtest.ID())
			require.NoError(t, e.Put(ctx, obj, nil))
			holder, rest := probeHolder(t, e, obj)

			require.NoError(t, holder.SetMode(m))
			tomb := probeTombstone(obj, es.CurrentEpoch()+5)
			require.NoError(t, e.Put(ctx, tomb, nil), "the delete is acknowledged")
			require.NoError(t, holder.SetMode(mode.ReadWrite))

			// The holder's metabase does not know the tombstone. (In
			// DEGRADED_READ_WRITE mode its bytes are written, without any
			// metabase record.)
			_, err := holder.Get(tomb.Address(), false)
			require.ErrorIs(t, err, apistatus.ErrObjectNotFound)
			_, err = rest[0].Get(tomb.Address(), false)
			require.NoError(t, err)

			// Reads: the engine asks the object's own shard first.
			_, err = e.Get(ctx, obj.Address())
			t.Logf("GET right after the shard is writable again: err=%v", err)
			require.NoError(t, err, "deleted object is served during the tombstone's lifetime")
			_, err = e.Head(ctx, obj.Address(), false)
			require.NoError(t, err)

			// A second PUT of the same tombstone (a peer's policer, a retry)
			// changes nothing.
			require.NoError(t, e.Put(ctx, tomb, nil))
			_, err = holder.Get(tomb.Address(), false)
			require.ErrorIs(t, err, apistatus.ErrObjectNotFound, "re-PUT does not repair the shard")

			// The policer lists it as a live object.
			listed := false
			var cur *Cursor
			for {
				addrs, c, err := e.ListWithCursor(ctx, 100, cur)
				if err != nil {
					break
				}
				for _, a := range addrs {
					if a.Address == obj.Address() {
						listed = true
					}
				}
				cur = c
			}
			require.True(t, listed, "the policer's listing has the deleted object")

			// The tombstone expires and is collected.
			probeExpire(es, e, 8)
			for _, sh := range e.unsortedShards() {
				_, err = sh.Get(tomb.Address(), false)
				require.ErrorIs(t, err, apistatus.ErrObjectNotFound, "tombstone is gone")
			}
			got, err := e.Get(ctx, obj.Address())
			require.NoError(t, err, "the object is an ordinary object again")
			require.Equal(t, obj.Payload(), got.Payload())
		})
	}
}

// The target reaches the node after the tombstone has expired there: it is
// stored as a new object. This is what every "stale copy somewhere" case ends
// in once a policer finds the copy.
func TestProbe_ObjectAcceptedAfterTombstoneExpired(t *testing.T) {
	ctx := context.Background()
	es := &asyncEpochState{e: 10}
	e := probeEngine(t, 2, es)

	obj := generateObjectWithCID(cidtest.ID())
	require.NoError(t, e.Put(ctx, obj, nil))
	tomb := probeTombstone(obj, es.CurrentEpoch()+5)
	require.NoError(t, e.Put(ctx, tomb, nil))

	// While the tombstone lives, the object is refused.
	time.Sleep(20 * probeGCInterval)
	for _, sh := range e.unsortedShards() {
		_, err := sh.Get(obj.Address(), true)
		require.ErrorIs(t, err, apistatus.ErrObjectNotFound, "bytes are collected")
	}
	require.ErrorIs(t, e.Put(ctx, obj, nil), apistatus.ErrObjectAlreadyRemoved)

	probeExpire(es, e, 8)
	err := e.Put(ctx, obj, nil)
	require.NoError(t, err, "after expiry nothing remembers the delete")
	_, err = e.Get(ctx, obj.Address())
	require.NoError(t, err)

	// The same tombstone, replayed after its expiry, is not refused by the
	// engine, and removes the object again until GC collects it once more.
	err = e.Put(ctx, tomb, nil)
	t.Logf("PUT of an expired tombstone: err=%v", err)
}
