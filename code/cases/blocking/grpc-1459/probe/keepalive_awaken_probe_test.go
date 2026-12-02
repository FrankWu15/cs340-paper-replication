// grpc#1459 probe -- after a client keepalive wake-up fails to reset awakenKeepalive, the keepalive goroutine
// blocks on <-t.awakenKeepalive while holding t.mu, and from then on any NewStream that takes t.mu hangs forever.
//
// Verdict: the second RPC never returns (go test -timeout kills it; the stacks show NewStream -> sync.Mutex.Lock).
//
// Lives at the repository root in package grpc_test, triggered through public APIs only, changing no internal symbols
// of the package under test.

package grpc_test

import (
	"context"
	"net"
	"testing"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/keepalive"
	testpb "google.golang.org/grpc/test/grpc_testing"
)

type probeTestServer struct{}

func (probeTestServer) EmptyCall(ctx context.Context, in *testpb.Empty) (*testpb.Empty, error) {
	return &testpb.Empty{}, nil
}

func (probeTestServer) UnaryCall(ctx context.Context, in *testpb.SimpleRequest) (*testpb.SimpleResponse, error) {
	return &testpb.SimpleResponse{}, nil
}

func (probeTestServer) StreamingOutputCall(in *testpb.StreamingOutputCallRequest, stream testpb.TestService_StreamingOutputCallServer) error {
	return nil
}

func (probeTestServer) StreamingInputCall(stream testpb.TestService_StreamingInputCallServer) error {
	return nil
}

func (probeTestServer) FullDuplexCall(stream testpb.TestService_FullDuplexCallServer) error {
	return nil
}

func (probeTestServer) HalfDuplexCall(stream testpb.TestService_HalfDuplexCallServer) error {
	return nil
}

func TestKeepaliveAwakenDeadlockProbe(t *testing.T) {
	lis, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	s := grpc.NewServer()
	testpb.RegisterTestServiceServer(s, probeTestServer{})
	go s.Serve(lis)
	defer s.Stop()

	// keepalive.Time is shortened so the keepalive goroutine reaches the dormant branch within a few ticks
	cc, err := grpc.Dial(lis.Addr().String(), grpc.WithInsecure(),
		grpc.WithKeepaliveParams(keepalive.ClientParameters{
			Time:    100 * time.Millisecond,
			Timeout: 100 * time.Millisecond,
		}))
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer cc.Close()

	c := testpb.NewTestServiceClient(cc)

	// the first RPC wakes keepalive; after that every "stale wake-up token" round leaves the keepalive goroutine
	// blocked on <-awakenKeepalive while holding t.mu. RPC 2 still returns; from RPC 3 on it hangs in NewStream's t.mu.Lock.
	for i := 1; i <= 4; i++ {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		if _, err := c.EmptyCall(ctx, &testpb.Empty{}); err != nil {
			cancel()
			t.Fatalf("RPC #%d: %v", i, err)
		}
		cancel()
		t.Logf("RPC #%d returned", i)
		time.Sleep(700 * time.Millisecond)
	}
	t.Logf("all 4 RPCs returned: the deadlock did not trigger")
}
