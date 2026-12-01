// Throwaway uploader for the rig: writes N small objects into a container
// through the given nodes, as the container owner. Not part of the probes.
package main

import (
	"context"
	"crypto/rand"
	"flag"
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/nspcc-dev/neo-go/pkg/crypto/keys"
	"github.com/nspcc-dev/neofs-sdk-go/client"
	cid "github.com/nspcc-dev/neofs-sdk-go/container/id"
	"github.com/nspcc-dev/neofs-sdk-go/object"
	"github.com/nspcc-dev/neofs-sdk-go/user"
	"github.com/nspcc-dev/neofs-sdk-go/version"
)

func main() {
	var (
		keyHex = flag.String("key", "", "owner private key, hex")
		cnrStr = flag.String("cid", "", "container")
		eps    = flag.String("endpoints", "", "comma-separated grpc://host:port")
		n      = flag.Int("n", 1000, "objects")
		size   = flag.Int("size", 1024, "payload size")
		conc   = flag.Int("c", 32, "workers")
	)
	flag.Parse()
	k, err := keys.NewPrivateKeyFromHex(*keyHex)
	if err != nil {
		fmt.Println("key:", err)
		os.Exit(1)
	}
	signer := user.NewAutoIDSignerRFC6979(k.PrivateKey)
	var cnr cid.ID
	if err := cnr.DecodeString(*cnrStr); err != nil {
		fmt.Println("cid:", err)
		os.Exit(1)
	}
	var clients []*client.Client
	for _, ep := range strings.Split(*eps, ",") {
		c, err := client.New(client.PrmInit{})
		if err != nil {
			panic(err)
		}
		var d client.PrmDial
		d.SetServerURI(ep)
		d.SetTimeout(10 * time.Second)
		d.SetStreamTimeout(30 * time.Second)
		if err := c.Dial(d); err != nil {
			fmt.Println("dial", ep, err)
			os.Exit(1)
		}
		clients = append(clients, c)
	}
	ni, err := clients[0].NetworkInfo(context.Background(), client.PrmNetworkInfo{})
	if err != nil {
		fmt.Println("netinfo:", err)
		os.Exit(1)
	}
	epoch := ni.CurrentEpoch()
	var ok, bad atomic.Int64
	var firstErr atomic.Value
	jobs := make(chan int)
	var wg sync.WaitGroup
	start := time.Now()
	for w := 0; w < *conc; w++ {
		wg.Add(1)
		go func(w int) {
			defer wg.Done()
			for i := range jobs {
				payload := make([]byte, *size)
				_, _ = rand.Read(payload)
				obj := object.New(cnr, signer.UserID())
				ver := version.Current()
				obj.SetVersion(&ver)
				obj.SetCreationEpoch(epoch)
				obj.SetPayload(payload)
				obj.SetPayloadSize(uint64(len(payload)))
				err := obj.SetVerificationFields(signer)
				hdr := *obj.CutPayload()
				ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
				var wr client.ObjectWriter
				if err == nil {
					wr, err = clients[(i+w)%len(clients)].ObjectPutInit(ctx, hdr, signer, client.PrmObjectPutInit{})
				}
				if err == nil {
					_, err = wr.Write(payload)
					if cerr := wr.Close(); err == nil {
						err = cerr
					}
				}
				cancel()
				if err != nil {
					bad.Add(1)
					firstErr.CompareAndSwap(nil, err.Error())
				} else {
					ok.Add(1)
				}
			}
		}(w)
	}
	for i := 0; i < *n; i++ {
		jobs <- i
	}
	close(jobs)
	wg.Wait()
	fmt.Printf("stored=%d failed=%d in %s firstErr=%v\n", ok.Load(), bad.Load(), time.Since(start).Round(time.Second), firstErr.Load())
}
