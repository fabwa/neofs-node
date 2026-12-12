package getsvc

import (
	"context"
	"io"
	"net"
	"testing"

	"github.com/nspcc-dev/neofs-node/internal/testutil"
	clientcore "github.com/nspcc-dev/neofs-node/pkg/core/client"
	sdkclient "github.com/nspcc-dev/neofs-sdk-go/client"
	apistatus "github.com/nspcc-dev/neofs-sdk-go/client/status"
	cid "github.com/nspcc-dev/neofs-sdk-go/container/id"
	neofscryptotest "github.com/nspcc-dev/neofs-sdk-go/crypto/test"
	"github.com/nspcc-dev/neofs-sdk-go/netmap"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	oid "github.com/nspcc-dev/neofs-sdk-go/object/id"
	oidtest "github.com/nspcc-dev/neofs-sdk-go/object/id/test"
	protonetmap "github.com/nspcc-dev/neofs-sdk-go/proto/netmap"
	protoobject "github.com/nspcc-dev/neofs-sdk-go/proto/object"
	protosession "github.com/nspcc-dev/neofs-sdk-go/proto/session"
	protostatus "github.com/nspcc-dev/neofs-sdk-go/proto/status"
	"github.com/nspcc-dev/neofs-sdk-go/user"
	"github.com/nspcc-dev/neofs-sdk-go/version"
	"github.com/stretchr/testify/require"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/test/bufconn"
)

// testGetServer responds to any GET with fixed messages.
type testGetServer struct {
	protoobject.UnimplementedObjectServiceServer
	protonetmap.UnimplementedNetmapServiceServer

	resps []*protoobject.GetResponse
}

func (x *testGetServer) Get(_ *protoobject.GetRequest, stream protoobject.ObjectService_GetServer) error {
	for i := range x.resps {
		if err := stream.Send(x.resps[i]); err != nil {
			return err
		}
	}
	return nil
}

func (*testGetServer) LocalNodeInfo(context.Context, *protonetmap.LocalNodeInfoRequest) (*protonetmap.LocalNodeInfoResponse, error) {
	var ni netmap.NodeInfo
	ni.SetPublicKey(make([]byte, 33))
	ni.SetNetworkEndpoints("localhost:8080")
	return &protonetmap.LocalNodeInfoResponse{
		Body: &protonetmap.LocalNodeInfoResponse_Body{
			Version:  version.Current().ProtoMessage(),
			NodeInfo: ni.ProtoMessage(),
		},
	}, nil
}

func (*testGetServer) NetworkInfo(context.Context, *protonetmap.NetworkInfoRequest) (*protonetmap.NetworkInfoResponse, error) {
	var ni netmap.NetworkInfo
	ni.SetMaxObjectSize(1)
	return &protonetmap.NetworkInfoResponse{
		Body: &protonetmap.NetworkInfoResponse_Body{
			NetworkInfo: ni.ProtoMessage(),
		},
	}, nil
}

type testSDKConn struct {
	clientcore.MultiAddressClient
	c *sdkclient.Client
}

func (x testSDKConn) ObjectGetInit(ctx context.Context, cnr cid.ID, id oid.ID, signer user.Signer, prm sdkclient.PrmObjectGet) (object.Object, *sdkclient.PayloadReader, error) {
	return x.c.ObjectGetInit(ctx, cnr, id, signer, prm)
}

func newTestGetConn(t *testing.T, resps ...*protoobject.GetResponse) clientWrapper {
	lis := bufconn.Listen(32 << 10)
	srv := grpc.NewServer()
	t.Cleanup(srv.Stop)

	handler := &testGetServer{resps: resps}
	protoobject.RegisterObjectServiceServer(srv, handler)
	protonetmap.RegisterNetmapServiceServer(srv, handler)

	go func() { _ = srv.Serve(lis) }()

	conn, err := grpc.NewClient("passthrough:///bufnet",
		grpc.WithContextDialer(func(ctx context.Context, _ string) (net.Conn, error) { return lis.DialContext(ctx) }),
		grpc.WithTransportCredentials(insecure.NewCredentials()),
	)
	require.NoError(t, err)
	t.Cleanup(func() { _ = conn.Close() })

	c, err := sdkclient.NewGRPC(t.Context(), conn, nil, 0)
	require.NoError(t, err)

	return clientWrapper{client: testSDKConn{c: c}}
}

func TestClientWrapper_GetPayloadOnly(t *testing.T) {
	key := neofscryptotest.ECDSAPrivateKey()
	payload := testutil.RandByteSlice(1 << 10)

	maintResp := &protoobject.GetResponse{
		MetaHeader: &protosession.ResponseMetaHeader{
			Status: &protostatus.Status{Code: protostatus.NodeUnderMaintenance},
		},
	}
	chunkResps := []*protoobject.GetResponse{
		{Body: &protoobject.GetResponse_Body{ObjectPart: &protoobject.GetResponse_Body_Chunk{Chunk: payload[:100]}}},
		{Body: &protoobject.GetResponse_Body{ObjectPart: &protoobject.GetResponse_Body_Chunk{Chunk: payload[100:]}}},
	}

	newExec := func(collectOnly bool) *execCtx {
		exec := &execCtx{
			ctx:         t.Context(),
			payloadOnly: true,
			collectOnly: collectOnly,
		}
		exec.prm.addr = oidtest.Address()
		return exec
	}

	t.Run("failure status", func(t *testing.T) {
		c := newTestGetConn(t, maintResp)

		// the stream is read later: the status must be known already
		_, _, err := c.get(newExec(true), &key)
		require.ErrorIs(t, err, apistatus.ErrNodeUnderMaintenance)

		// the stream is read right away: the status comes with the first read
		_, rdr, err := c.get(newExec(false), &key)
		require.NoError(t, err)
		_, err = io.ReadAll(rdr)
		require.ErrorIs(t, err, apistatus.ErrNodeUnderMaintenance)
	})

	for _, tc := range []struct {
		name  string
		resps []*protoobject.GetResponse
		exp   []byte
	}{
		{name: "payload", resps: chunkResps, exp: payload},
		{name: "empty payload", exp: []byte{}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := newTestGetConn(t, tc.resps...)

			for _, collectOnly := range []bool{true, false} {
				_, rdr, err := c.get(newExec(collectOnly), &key)
				require.NoError(t, err)
				got, err := io.ReadAll(rdr)
				require.NoError(t, err)
				require.Equal(t, tc.exp, got)
				require.NoError(t, rdr.Close())
			}
		})
	}
}
