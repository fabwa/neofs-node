// tsput sends ready (signed by the client) TOMBSTONE objects through a given node, as an SDK client that
// forms objects itself would do. Test tool, not part of the node.
package main

import (
	"context"
	"flag"
	"fmt"
	"os"
	"strconv"
	"time"

	"github.com/nspcc-dev/neo-go/pkg/wallet"
	"github.com/nspcc-dev/neofs-sdk-go/client"
	cid "github.com/nspcc-dev/neofs-sdk-go/container/id"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	oid "github.com/nspcc-dev/neofs-sdk-go/object/id"
	"github.com/nspcc-dev/neofs-sdk-go/user"
)

func main() {
	wPath := flag.String("wallet", "/rig/wallets/user.json", "")
	pass := flag.String("pass", "bench", "")
	ep := flag.String("ep", "", "host:port")
	cnrS := flag.String("cid", "", "")
	exp := flag.Uint64("exp", 0, "expiration epoch of the tombstones")
	flag.Parse()

	w, err := wallet.NewWalletFromFile(*wPath)
	check(err)
	acc := w.Accounts[0]
	check(acc.Decrypt(*pass, w.Scrypt))
	signer := user.NewAutoIDSigner(acc.PrivateKey().PrivateKey)

	var cnr cid.ID
	check(cnr.DecodeString(*cnrS))

	c, err := client.New(client.PrmInit{})
	check(err)
	var pd client.PrmDial
	pd.SetServerURI(*ep)
	pd.SetTimeout(10 * time.Second)
	pd.SetStreamTimeout(30 * time.Second)
	check(c.Dial(pd))

	for _, s := range flag.Args() {
		var id oid.ID
		check(id.DecodeString(s))

		obj := object.New(cnr, signer.UserID())
		var a object.Attribute
		a.SetKey(object.AttributeExpirationEpoch) //nolint:staticcheck
		a.SetValue(strconv.FormatUint(*exp, 10))
		obj.SetAttributes(a)
		obj.AssociateDeleted(id)
		check(obj.SetVerificationFields(signer))

		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
		wr, err := c.ObjectPutInit(ctx, *obj, signer, client.PrmObjectPutInit{})
		if err == nil {
			err = wr.Close()
		}
		cancel()
		if err != nil {
			fmt.Printf("%s tombstone %s: %v\n", s, obj.GetID(), err)
			continue
		}
		fmt.Printf("%s tombstone %s: stored\n", s, wr.GetResult().StoredObjectID())
	}
}

func check(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
