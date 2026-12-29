// plbackup decrypts and encrypts Projectivy Launcher's settings files.
// Format: 16-byte salt, 16-byte IV, AES-256-CBC with PKCS#5 padding. The key is
// the app's own fixed phrase hashed 10000 times with the salt.
package main

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"fmt"
	"io"
	"os"
)

func key(salt []byte) []byte {
	k := []byte("walt_sent_me")
	for i := 0; i < 10000; i++ {
		h := sha256.Sum256(append(append([]byte{}, k...), salt...))
		k = h[:]
	}
	return k
}

func decrypt(in []byte) ([]byte, error) {
	if len(in) < 48 || len(in)%16 != 0 {
		return nil, fmt.Errorf("not a Projectivy settings file")
	}
	block, err := aes.NewCipher(key(in[:16]))
	if err != nil {
		return nil, err
	}
	out := make([]byte, len(in)-32)
	cipher.NewCBCDecrypter(block, in[16:32]).CryptBlocks(out, in[32:])
	n := int(out[len(out)-1])
	if n < 1 || n > 16 || !bytes.Equal(out[len(out)-n:], bytes.Repeat([]byte{byte(n)}, n)) {
		return nil, fmt.Errorf("cannot decrypt: the app may have changed its format")
	}
	return out[:len(out)-n], nil
}

func encrypt(in []byte) ([]byte, error) {
	head := make([]byte, 32)
	if _, err := rand.Read(head); err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(key(head[:16]))
	if err != nil {
		return nil, err
	}
	n := 16 - len(in)%16
	data := append(append([]byte{}, in...), bytes.Repeat([]byte{byte(n)}, n)...)
	cipher.NewCBCEncrypter(block, head[16:32]).CryptBlocks(data, data)
	return append(head, data...), nil
}

func main() {
	ops := map[string]func([]byte) ([]byte, error){"decrypt": decrypt, "encrypt": encrypt}
	if len(os.Args) != 2 || ops[os.Args[1]] == nil {
		fmt.Fprintln(os.Stderr, "usage: plbackup decrypt|encrypt <in >out")
		os.Exit(2)
	}
	in, err := io.ReadAll(os.Stdin)
	if err == nil {
		in, err = ops[os.Args[1]](in)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "plbackup:", err)
		os.Exit(1)
	}
	os.Stdout.Write(in)
}
