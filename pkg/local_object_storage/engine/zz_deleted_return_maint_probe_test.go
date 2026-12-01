package engine

import (
	"context"
	"fmt"
	"path/filepath"
	"testing"
	"time"

	"github.com/nspcc-dev/neofs-node/pkg/local_object_storage/blobstor"
	meta "github.com/nspcc-dev/neofs-node/pkg/local_object_storage/metabase"
	"github.com/nspcc-dev/neofs-node/pkg/local_object_storage/shard"
	"github.com/nspcc-dev/neofs-node/pkg/local_object_storage/shard/mode"
	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	cidtest "github.com/nspcc-dev/neofs-sdk-go/container/id/test"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	oid "github.com/nspcc-dev/neofs-sdk-go/object/id"
	"github.com/stretchr/testify/require"
)

func probeAddFreshShard(t *testing.T, e *StorageEngine, es *asyncEpochState, gcInterval time.Duration) (blobstor.ID, shardWrapper) {
	t.Helper()
	dir := t.TempDir()
	id, err := e.AddShard(
		shard.WithBlobstor(newStorage(filepath.Join(dir, "fstree"))),
		shard.WithMetaBaseOptions(
			meta.WithPath(filepath.Join(dir, "metabase")),
			meta.WithPermissions(0700),
			meta.WithEpochState(es),
			meta.WithMaxBatchDelay(time.Microsecond),
		),
		shard.WithExpiredObjectsCallback(e.processExpiredObjects),
		shard.WithGCRemoverSleepInterval(gcInterval),
		shard.WithContainerPayments(containerPaymantsStub{}),
	)
	require.NoError(t, err)
	sh := e.getShard(id.String())
	require.NotNil(t, sh.Shard)
	return id, sh
}

// StorageEngine.Evacuate does not skip an object that another shard
// refuses with ErrObjectAlreadyRemoved. Routine drive replacement: X is on S0,
// S0 is set read-only, tombstone T for X is PUT through the engine and lands on
// S1 and S2 (not S0). If a fresh 4th shard S3 without T exists, Evacuate skips
// S1/S2's ErrObjectAlreadyRemoved and stores X live on S3. If every remaining
// shard holds T, Evacuate hands X to faultHandler instead of dropping it.
func TestProbe_EvacuateDoesNotSkipRemoved(t *testing.T) {
	t.Run("spare_shard_without_tombstone", func(t *testing.T) {
		ctx := context.Background()
		es := &asyncEpochState{e: 10}
		e := probeEngine(t, 3, es)

		x := generateObjectWithCID(cidtest.ID())
		require.NoError(t, e.Put(ctx, x, nil))
		s0, others := probeHolder(t, e, x)
		require.Len(t, others, 2)

		require.NoError(t, s0.SetMode(mode.ReadOnly))

		tomb := probeTombstone(x, es.CurrentEpoch()+5)
		require.NoError(t, e.Put(ctx, tomb, nil))

		for _, sh := range others {
			_, err := sh.Get(tomb.Address(), false)
			require.NoError(t, err, "remaining shard should hold tombstone")
			_, err = sh.Exists(x.Address(), false)
			require.ErrorIs(t, err, apistatus.ErrObjectAlreadyRemoved)
		}
		_, err := s0.Get(tomb.Address(), false)
		require.ErrorIs(t, err, apistatus.ErrObjectNotFound, "read-only S0 missed tombstone")

		// Add a fresh 4th shard S3 after the delete; S3 does not have T.
		_, s3 := probeAddFreshShard(t, e, es, probeGCInterval)

		var faulted []oid.Address
		count, err := e.Evacuate(ctx, []blobstor.ID{s0.ID()}, false, func(addr oid.Address, _ *object.Object) error {
			faulted = append(faulted, addr)
			return nil
		})
		t.Logf("Evacuate with fresh S3: count=%d err=%v faultHandlerCalls=%d", count, err, len(faulted))
		require.NoError(t, err)
		require.Equal(t, 1, count)
		require.Empty(t, faulted)

		got, err := s3.Get(x.Address(), false)
		t.Logf("S3.Get(X) after Evacuate: err=%v (S1/S2 still have T)", err)
		require.NoError(t, err, "deleted object X ended up stored live on shard S3 without T")
		require.Equal(t, x.Payload(), got.Payload())
	})

	t.Run("all_remaining_shards_hold_tombstone", func(t *testing.T) {
		ctx := context.Background()
		es := &asyncEpochState{e: 10}
		e := probeEngine(t, 3, es)

		x := generateObjectWithCID(cidtest.ID())
		require.NoError(t, e.Put(ctx, x, nil))
		s0, others := probeHolder(t, e, x)
		require.Len(t, others, 2)

		require.NoError(t, s0.SetMode(mode.ReadOnly))

		tomb := probeTombstone(x, es.CurrentEpoch()+5)
		require.NoError(t, e.Put(ctx, tomb, nil))

		for _, sh := range others {
			_, err := sh.Exists(x.Address(), false)
			require.ErrorIs(t, err, apistatus.ErrObjectAlreadyRemoved)
		}

		// Without faultHandler, Evacuate fails instead of skipping X.
		countNil, errNil := e.Evacuate(ctx, []blobstor.ID{s0.ID()}, false, nil)
		t.Logf("Evacuate with nil faultHandler when all remaining shards hold T: count=%d err=%v", countNil, errNil)
		require.ErrorIs(t, errNil, errPutShard)
		require.Zero(t, countNil)

		// With faultHandler, Evacuate hands deleted X to faultHandler instead of dropping it.
		var faulted []oid.Address
		count, err := e.Evacuate(ctx, []blobstor.ID{s0.ID()}, false, func(addr oid.Address, obj *object.Object) error {
			faulted = append(faulted, addr)
			require.Equal(t, x.Payload(), obj.Payload())
			return nil
		})
		t.Logf("Evacuate with faultHandler when all remaining shards hold T: count=%d err=%v faulted=%v", count, err, faulted)
		require.NoError(t, err)
		require.Equal(t, 1, count)
		require.Equal(t, []oid.Address{x.Address()}, faulted, "deleted object X handed to faultHandler")
	})
}

func probeEngineWithGCInterval(t *testing.T, n int, es *asyncEpochState, gcInterval time.Duration) *StorageEngine {
	t.Helper()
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
			shard.WithGCRemoverSleepInterval(gcInterval),
			shard.WithContainerPayments(containerPaymantsStub{}),
		)
		require.NoError(t, err)
	}
	require.NoError(t, e.Init())
	return e
}
