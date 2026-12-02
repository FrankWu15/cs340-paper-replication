// etcd#6278 driver: campaign on the "test" prefix while "testa" already exists
// The buggy version waits on the wrong key, so Campaign runs until the ctx times out; the fixed version succeeds at once.
package main

import (
	"context"
	"fmt"
	"time"

	"github.com/coreos/etcd/clientv3"
	"github.com/coreos/etcd/clientv3/concurrency"
)

func main() {
	cli, err := clientv3.New(clientv3.Config{
		Endpoints:   []string{"127.0.0.1:23791"},
		DialTimeout: 3 * time.Second,
	})
	if err != nil {
		fmt.Println("DIAL_FAIL:", err)
		return
	}
	defer cli.Close()

	// place an existing key under the "test" prefix -- the trigger condition for the bug
	if _, err := cli.Put(context.TODO(), "testa", "value"); err != nil {
		fmt.Println("PUT_FAIL:", err)
		return
	}

	s, err := concurrency.NewSession(cli)
	if err != nil {
		fmt.Println("SESSION_FAIL:", err)
		return
	}
	defer s.Close()

	e := concurrency.NewElection(s, "test")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	start := time.Now()
	if err := e.Campaign(ctx, "abc"); err != nil {
		fmt.Printf("CAMPAIGN_FAIL after %.2fs: %v\n", time.Since(start).Seconds(), err)
		return
	}
	fmt.Printf("CAMPAIGN_OK after %.2fs\n", time.Since(start).Seconds())
}
