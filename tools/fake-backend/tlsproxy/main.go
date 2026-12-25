// Command tlsproxy serves the local fake backend over HTTPS.
//
// The app only accepts HTTPS game, poster and player URLs, so the fake
// backend has to be HTTPS too. At start this makes a throwaway local
// certificate authority and a certificate for localhost and 127.0.0.1,
// writes the authority's PEM to -ca-out (add it to a simulator with
// `xcrun simctl keychain <udid> add-root-cert <file>`), and forwards
// every request to the plain HTTP generator server.
//
// Test-only. It listens on the loopback interface and the keys live only
// in memory.
package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"flag"
	"log"
	"math/big"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:8443", "HTTPS address to listen on")
	upstream := flag.String("upstream", "http://127.0.0.1:8080", "plain HTTP fake backend")
	signInListen := flag.String("sign-in-listen", "", "second HTTPS address, for the sign-in practice server")
	signInUpstream := flag.String("sign-in-upstream", "", "plain HTTP sign-in practice server")
	caOut := flag.String("ca-out", "fake-backend-ca.pem", "where to write the local CA certificate")
	flag.Parse()

	cert, caPEM, err := makeCertificates()
	if err != nil {
		log.Fatalf("certificates: %v", err)
	}
	if err := os.WriteFile(*caOut, caPEM, 0o644); err != nil {
		log.Fatalf("write CA: %v", err)
	}

	// Both servers share the certificate, so a simulator trusts one authority.
	if *signInListen != "" {
		go serve(*signInListen, *signInUpstream, cert)
	}
	log.Printf("local CA at %s", *caOut)
	serve(*listen, *upstream, cert)
}

// serve forwards HTTPS requests on listen to a plain HTTP server. It only
// returns by ending the process.
func serve(listen, upstream string, cert tls.Certificate) {
	target, err := url.Parse(upstream)
	if err != nil || target.Host == "" {
		log.Fatalf("upstream %q is not a URL (%v)", upstream, err)
	}
	proxy := httputil.NewSingleHostReverseProxy(target)
	proxy.FlushInterval = -1
	base := proxy.Director
	proxy.Director = func(r *http.Request) {
		base(r)
		r.Header.Set("X-Forwarded-Proto", "https")
	}
	// run.sh waits for this line: it means the simulator has accepted the
	// certificate and finished a request, so the app's first one is quick.
	var warm sync.Once
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/healthz" && !strings.HasPrefix(r.UserAgent(), "curl/") {
			warm.Do(func() { log.Print("simulator warm-up request served") })
		}
		proxy.ServeHTTP(w, r)
	})
	srv := &http.Server{
		Addr:    listen,
		Handler: handler,
		// net/http also uses this as the TLS handshake deadline. On a freshly
		// booted simulator the client can take well over 10 s to evaluate
		// the local CA mid-handshake (seen in CI as "TLS handshake error ...
		// i/o timeout" and a feed error in the app), so allow it time.
		ReadHeaderTimeout: 2 * time.Minute,
		TLSConfig: &tls.Config{
			Certificates: []tls.Certificate{cert},
			MinVersion:   tls.VersionTLS12,
		},
	}
	log.Printf("fake backend HTTPS on https://%s -> %s", listen, target)
	log.Fatal(srv.ListenAndServeTLS("", ""))
}

// makeCertificates returns a leaf certificate for localhost signed by a new
// local CA, plus the CA in PEM form. Lifetimes stay well under Apple's
// 825-day limit for TLS server certificates.
func makeCertificates() (tls.Certificate, []byte, error) {
	now := time.Now().Add(-time.Hour)
	caKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, nil, err
	}
	caTemplate := &x509.Certificate{
		SerialNumber:          big.NewInt(now.UnixNano()),
		Subject:               pkix.Name{CommonName: "Hephaestus fake backend local CA", Organization: []string{"Hephaestus test"}},
		NotBefore:             now,
		NotAfter:              now.Add(30 * 24 * time.Hour),
		KeyUsage:              x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
		BasicConstraintsValid: true,
		IsCA:                  true,
		MaxPathLenZero:        true,
	}
	caDER, err := x509.CreateCertificate(rand.Reader, caTemplate, caTemplate, &caKey.PublicKey, caKey)
	if err != nil {
		return tls.Certificate{}, nil, err
	}
	ca, err := x509.ParseCertificate(caDER)
	if err != nil {
		return tls.Certificate{}, nil, err
	}

	leafKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, nil, err
	}
	leafTemplate := &x509.Certificate{
		SerialNumber: big.NewInt(now.UnixNano() + 1),
		Subject:      pkix.Name{CommonName: "localhost"},
		NotBefore:    now,
		NotAfter:     now.Add(30 * 24 * time.Hour),
		KeyUsage:     x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		DNSNames:     []string{"localhost"},
		IPAddresses:  []net.IP{net.ParseIP("127.0.0.1"), net.ParseIP("::1")},
	}
	leafDER, err := x509.CreateCertificate(rand.Reader, leafTemplate, ca, &leafKey.PublicKey, caKey)
	if err != nil {
		return tls.Certificate{}, nil, err
	}
	cert := tls.Certificate{Certificate: [][]byte{leafDER, caDER}, PrivateKey: leafKey}
	return cert, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: caDER}), nil
}
