package wallet

import (
	"bytes"
	"encoding/hex"
	"path/filepath"
	"testing"

	"github.com/asdine/storm"
	"github.com/kevinburke/nacl"
	"github.com/kevinburke/nacl/secretbox"
	"golang.org/x/crypto/scrypt"
)

func TestMnemonicRecords(t *testing.T) {
	pass := []byte("temporary password")
	const phrase = "test mnemonic contents"
	a, err := encryptWalletMnemonic(pass, phrase)
	if err != nil {
		t.Fatal(err)
	}
	b, err := encryptWalletMnemonic(pass, phrase)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Equal(a[:mnemonicHeaderLen], b[:mnemonicHeaderLen]) {
		t.Fatal("salt reused")
	}
	for _, record := range [][]byte{a, b} {
		if got, err := decryptWalletMnemonic(pass, record); err != nil || got != phrase {
			t.Fatal("record did not round-trip")
		}
		if _, err := decryptWalletMnemonic([]byte("wrong"), record); err == nil {
			t.Fatal("incorrect password accepted")
		}
	}
	if _, err := decryptWalletMnemonic(pass, a[:mnemonicHeaderLen-1]); err == nil {
		t.Fatal("truncated header accepted")
	}
	for _, i := range []int{len(mnemonicMagic), mnemonicHeaderLen - 1, len(a) - 1} {
		corrupt := bytes.Clone(a)
		corrupt[i] ^= 1
		if _, err := decryptWalletMnemonic(pass, corrupt); err == nil {
			t.Fatal("modified record accepted")
		}
	}
}

func TestLegacyMigrationAndBackupRetry(t *testing.T) {
	const pass = "disposable password"
	const phrase = "test legacy backup"
	// Encode with the exact pre-migration storage format.
	hash, err := scrypt.Key([]byte(pass), nil, 1<<15, 8, 1, 32)
	if err != nil {
		t.Fatal(err)
	}
	key, err := nacl.Load(hex.EncodeToString(hash))
	if err != nil {
		t.Fatal(err)
	}
	legacy := secretbox.EasySeal([]byte(phrase), key)
	path := filepath.Join(t.TempDir(), "wallet.db")
	open := func() *storm.DB {
		db, err := storm.Open(path)
		if err != nil {
			t.Fatal(err)
		}
		return db
	}
	w := &Wallet{Name: "legacy", EncryptedMnemonic: legacy, db: open()}
	if err := w.db.Save(w); err != nil {
		t.Fatal(err)
	}
	if err := w.db.Close(); err != nil {
		t.Fatal(err)
	}
	if got, err := w.DecryptSeed(pass); err != nil || got != phrase {
		t.Fatal("failed upgrade prevented recovery")
	}
	if ok, err := w.VerifySeedForWallet(phrase, pass); err == nil || ok || w.IsBackedUp || !bytes.Equal(w.EncryptedMnemonic, legacy) {
		t.Fatal("save failure published a change")
	}
	w.db = open()
	if ok, err := w.VerifySeedForWallet("wrong", pass); err == nil || ok {
		t.Fatal("incorrect backup accepted")
	}
	if ok, err := w.VerifySeedForWallet(phrase, pass); err != nil || !ok {
		t.Fatal("retry failed", err)
	}
	if err := w.db.Close(); err != nil {
		t.Fatal(err)
	}
	db := open()
	defer db.Close()
	var saved Wallet
	if err := db.One("Name", "legacy", &saved); err != nil {
		t.Fatal(err)
	}
	if !saved.IsBackedUp || !bytes.HasPrefix(saved.EncryptedMnemonic, []byte(mnemonicMagic)) {
		t.Fatal("verification or upgrade not persisted")
	}
	if got, err := decryptWalletMnemonic([]byte(pass), saved.EncryptedMnemonic); err != nil || got != phrase {
		t.Fatal("upgraded record unreadable")
	}
}
