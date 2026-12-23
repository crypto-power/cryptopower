package chains

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcutil/base58"
	"github.com/ethereum/go-ethereum/crypto"
	"github.com/fbsobreira/gotron-sdk/pkg/proto/core"
	sol "github.com/gagliardetto/solana-go"
	"github.com/tyler-smith/go-bip39"
	"google.golang.org/protobuf/proto"
)

var example = strings.Repeat("abandon ", 11) + "about"

func TestAccounts(t *testing.T) {
	for chain, want := range map[string]string{SOL: "HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk", TRX: "TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH"} {
		got, err := Address(example, chain)
		if err != nil || got != want {
			t.Errorf("%s %s %v", chain, got, err)
		}
	}
	for _, bad := range []string{"", "0", "-1", "+1", "1.", "1e3", "1.1234567", "1.2.3", "9223372036854775808"} {
		if _, err := units(bad, USDT); err == nil {
			t.Error(bad)
		}
	}
	if _, err := tronAddress("TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdX"); err == nil {
		t.Error("invalid checksum accepted")
	}
}

func TestTransfers(t *testing.T) {
	for name, client := range map[string]Client{"mainnet": Mainnet(), "testnet": Testnet()} {
		t.Run(name, func(t *testing.T) { testTransfers(t, client) })
	}
}
func testTransfers(t *testing.T, client Client) {
	expectedMint, expectedToken := mint, tronUSDT
	if client.testnet {
		expectedMint, expectedToken = devnetMint, nileUSDT
	}

	other, _ := bip39.NewMnemonic(bytes.Repeat([]byte{7}, 32))
	for _, chain := range []string{SOL, TRX} {
		for _, asset := range []string{chain, USDT} {
			t.Run(chain+"-"+asset, func(t *testing.T) {
				from, _ := Address(example, chain)
				to, _ := Address(other, chain)
				server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
					var p params
					if json.NewDecoder(r.Body).Decode(&p) != nil {
						t.Error("request")
						return
					}
					reply := func(v any) { json.NewEncoder(w).Encode(v) }
					switch r.URL.Path {
					case "/wallet/getblock":
						if p["id_or_num"] == "0" {
							reply(params{"blockID": "0000000000000000d698d4192c56cb6be724a558448e2684802de4d6cd8690dc"})
							return
						}
						reply(params{"blockID": "0000000000000023" + strings.Repeat("12", 24), "block_header": params{"raw_data": params{"timestamp": time.Now().UnixMilli(), "number": 35}}})
					case "/wallet/getaccount":
						reply(params{"balance": 1200000, "address": from})
					case "/wallet/triggerconstantcontract":
						if p["contract_address"] != expectedToken {
							t.Error("wrong token")
						}
						reply(params{"result": params{"result": true}, "constant_result": []string{fmt.Sprintf("%064x", 2340000)}})
					case "/wallet/broadcasthex":
						wire, _ := hex.DecodeString(p["transaction"].(string))
						var tx core.Transaction
						if proto.Unmarshal(wire, &tx) != nil || len(tx.Signature) != 1 || len(tx.RawData.Contract) != 1 {
							t.Error("bad protobuf")
							return
						}
						raw, _ := proto.Marshal(tx.RawData)
						hash := sha256.Sum256(raw)
						pub, err := crypto.SigToPub(hash[:], tx.Signature[0])
						if err != nil || base58.CheckEncode(crypto.PubkeyToAddress(*pub).Bytes(), 0x41) != from {
							t.Error("bad signer")
						}
						target, _ := tronAddress(to)
						a := tx.RawData.Contract[0].Parameter
						if asset == TRX {
							var tr core.TransferContract
							if a.UnmarshalTo(&tr) != nil || tr.Amount != 1230000 || !bytes.Equal(target, tr.ToAddress) {
								t.Error("TRX transfer")
							}
						} else {
							var tr core.TriggerSmartContract
							usdt, _ := tronAddress(expectedToken)
							if a.UnmarshalTo(&tr) != nil || !bytes.Equal(tr.ContractAddress, usdt) || len(tr.Data) != 68 || hex.EncodeToString(tr.Data[:4]) != "a9059cbb" || !bytes.Equal(tr.Data[16:36], target[1:]) || binary.BigEndian.Uint64(tr.Data[60:]) != 1230000 || tx.RawData.FeeLimit != energyLimitSun {
								t.Error("TRC-20 transfer")
							}
						}
						reply(params{"result": true, "txid": hex.EncodeToString(hash[:])})
					case "/":
						var value any
						switch p["method"] {
						case "getGenesisHash":
							value = "EtWTRABZaYq6iMfeYKouRu166VU2xqa1wcaWoxPkrZBG"
						case "getAccountInfo":
							value = params{"value": nil}
						case "getBalance":
							value = params{"value": 1200000000}
						case "getLatestBlockhash":
							value = params{"value": params{"blockhash": to}}
						case "getFeeForMessage":
							value = params{"value": 5000}
						case "getMinimumBalanceForRentExemption":
							value = 2039280
						case "sendTransaction":
							wire, _ := base64.StdEncoding.DecodeString(p["params"].([]any)[0].(string))
							tx, err := sol.TransactionFromBytes(wire)
							if err != nil || tx.VerifySignatures() != nil || tx.Message.AccountKeys[0].String() != from {
								t.Error("bad signature")
								return
							}
							ix := tx.Message.Instructions
							if asset == SOL {
								if len(ix) != 1 || tx.Message.AccountKeys[ix[0].Accounts[1]].String() != to || binary.LittleEndian.Uint64(ix[0].Data[4:]) != 1230000000 {
									t.Error("SOL transfer")
								}
							} else {
								dst, _, _ := sol.FindAssociatedTokenAddress(sol.MustPublicKeyFromBase58(to), expectedMint)
								if len(ix) != 2 || ix[0].Data[0] != 1 || ix[1].Data[0] != 12 || ix[1].Data[9] != 6 || binary.LittleEndian.Uint64(ix[1].Data[1:9]) != 1230000 || tx.Message.AccountKeys[ix[1].Accounts[2]] != dst {
									t.Error("SPL transfer")
								}
							}
							value = tx.Signatures[0].String()
						default:
							t.Error("unexpected RPC", p["method"])
						}
						reply(params{"result": value})
					default:
						t.Error("unexpected path")
					}
				}))
				defer server.Close()
				client.SOLURL, client.TRXURL = server.URL, server.URL
				b, err := client.Balances(t.Context(), chain, from)
				if err != nil || b.Native != "1.2" || (chain == TRX && b.Token != "2.34") {
					t.Fatal(b, err)
				}
				review, err := client.Prepare(t.Context(), chain, asset, from, to, "1.23")
				if err != nil {
					t.Fatal(err)
				}
				wrongNetwork := client
				wrongNetwork.testnet = !client.testnet
				if _, err = wrongNetwork.Send(t.Context(), review, example); err == nil {
					t.Fatal("review accepted on another network")
				}
				if _, err = client.Send(t.Context(), review, other); err == nil {
					t.Fatal("wrong seed")
				}
				submitted, err := client.Send(t.Context(), review, example)
				if err != nil || !strings.HasPrefix(submitted.State, "Submitted.") {
					t.Fatal(submitted, err)
				}
				review.expires = time.Now().Add(-time.Second)
				if _, err = client.Send(t.Context(), review, example); err == nil {
					t.Fatal("expired")
				}
			})
		}
	}
}

func TestRejectUnexpectedTestCluster(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, `{"result":"other","blockID":"other"}`)
	}))
	defer server.Close()
	c := Testnet()
	c.SOLURL, c.TRXURL = server.URL, server.URL
	for _, chain := range []string{SOL, TRX} {
		if _, err := c.Prepare(t.Context(), chain, chain, "from", "to", "1"); err != invalid {
			t.Fatalf("unexpected cluster for %s: %v", chain, err)
		}
	}
}
