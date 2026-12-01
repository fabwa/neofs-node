package tombstone

// Probes for "a deleted object comes back": tombstone verification refuses a
// tombstone whenever HEAD of its target returns any error other than
// ErrObjectAlreadyRemoved or SplitInfoError.

import (
	"context"
	"testing"

	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	cidtest "github.com/nspcc-dev/neofs-sdk-go/container/id/test"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	oid "github.com/nspcc-dev/neofs-sdk-go/object/id"
	oidtest "github.com/nspcc-dev/neofs-sdk-go/object/id/test"
	"github.com/nspcc-dev/neofs-sdk-go/version"
	"github.com/stretchr/testify/require"
)

// tombstone.Verifier.VerifyTombStoneWithoutPayload calls Head on the
// tombstone's target and rejects the tombstone if Head fails with anything
// other than apistatus.ErrObjectAlreadyRemoved or *object.SplitInfoError.
// In particular, ErrNodeUnderMaintenance and ErrObjectNotFound both cause
// verification to fail, whereas ErrObjectAlreadyRemoved (and SplitInfoError)
// are accepted with nil.
func TestProbe_TombstoneRefusedWhenTargetLookupFails(t *testing.T) {
	ctx := context.Background()
	cnr := cidtest.ID()
	targetID := oidtest.ID()
	targetAddr := oid.NewAddress(cnr, targetID)

	ver := version.New(2, 18)
	var tomb object.Object
	tomb.SetVersion(&ver)
	tomb.SetContainerID(cnr)
	tomb.SetType(object.TypeTombstone)
	tomb.SetAttributes(object.NewAttribute("__NEOFS__EXPIRATION_EPOCH", "100"))
	tomb.AssociateDeleted(targetID)

	t.Run("head_returns_node_under_maintenance", func(t *testing.T) {
		os := &testObjectSource{
			head: map[oid.Address]headRes{
				targetAddr: {err: apistatus.ErrNodeUnderMaintenance},
			},
		}
		err := NewVerifier(os).VerifyTombStoneWithoutPayload(ctx, tomb)
		t.Logf("Head=ErrNodeUnderMaintenance -> VerifyTombStoneWithoutPayload err=%v", err)
		require.ErrorIs(t, err, apistatus.ErrNodeUnderMaintenance, "verifier rejects tombstone on maintenance error")
	})

	t.Run("head_returns_object_not_found", func(t *testing.T) {
		os := &testObjectSource{
			head: map[oid.Address]headRes{
				targetAddr: {err: apistatus.ErrObjectNotFound},
			},
		}
		err := NewVerifier(os).VerifyTombStoneWithoutPayload(ctx, tomb)
		t.Logf("Head=ErrObjectNotFound -> VerifyTombStoneWithoutPayload err=%v", err)
		require.ErrorIs(t, err, apistatus.ErrObjectNotFound, "verifier rejects tombstone when target is not found")
	})

	t.Run("head_returns_object_already_removed", func(t *testing.T) {
		os := &testObjectSource{
			head: map[oid.Address]headRes{
				targetAddr: {err: apistatus.ErrObjectAlreadyRemoved},
			},
		}
		err := NewVerifier(os).VerifyTombStoneWithoutPayload(ctx, tomb)
		t.Logf("Head=ErrObjectAlreadyRemoved -> VerifyTombStoneWithoutPayload err=%v", err)
		require.NoError(t, err, "verifier accepts tombstone when target is already removed")
	})

	t.Run("head_returns_split_info", func(t *testing.T) {
		os := &testObjectSource{
			head: map[oid.Address]headRes{
				targetAddr: {err: object.NewSplitInfoError(object.NewSplitInfo())},
			},
		}
		err := NewVerifier(os).VerifyTombStoneWithoutPayload(ctx, tomb)
		t.Logf("Head=SplitInfoError -> VerifyTombStoneWithoutPayload err=%v", err)
		require.NoError(t, err, "verifier accepts tombstone when target returns SplitInfoError")
	})
}
