//go:build simnet

package flutterbridge

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcutil"
	btcchain "github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/integration/rpctest"
	"github.com/btcsuite/btcd/txscript"
	btcwire "github.com/btcsuite/btcd/wire"
	w "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	swap "github.com/crypto-power/cryptopower/libwallet/instantswap"
	api "github.com/crypto-power/instantswap/instantswap"
	"github.com/decred/dcrd/chaincfg/chainhash"
	"github.com/decred/dcrd/chaincfg/v3"
	"github.com/decred/dcrd/txscript/v4/stdaddr"
	"github.com/decred/dcrd/wire"
	"github.com/decred/dcrtest/dcrdtest"
)

// Only the provider is simulated. Both payment legs use private mined chains.
type simExchange struct {
	api.IDExchange
	deposit, payout string
}

func (p *simExchange) GetExchangeRateInfo(q api.ExchangeRateRequest) (api.ExchangeRateInfo, error) {
	if q.From != "DCR" || q.To != "BTC" || q.Amount != 0.15 {
		return api.ExchangeRateInfo{}, errors.New("unexpected quote")
	}
	return api.ExchangeRateInfo{ExchangeRate: 0.1, EstimatedAmount: 0.015, Signature: "local-quote"}, nil
}

func (p *simExchange) CreateOrder(q api.CreateOrder) (api.CreateResultInfo, error) {
	if q.Signature != "local-quote" || q.FromCurrency != "DCR" || q.ToCurrency != "BTC" || q.InvoicedAmount != 0.15 ||
		q.RefundAddress == "" || q.Destination == "" {
		return api.CreateResultInfo{}, errors.New("invalid order")
	}
	return api.CreateResultInfo{
		UUID: "local", DepositAddress: p.deposit, Destination: q.Destination,
		FromCurrency: q.FromCurrency, ToCurrency: q.ToCurrency,
		InvoicedAmount: q.InvoicedAmount, OrderedAmount: 0.015, ExchangeRate: 0.1,
	}, nil
}

func (p *simExchange) OrderInfo(id string, extras ...string) (api.OrderInfoResult, error) {
	if id != "local" || p.payout == "" {
		return api.OrderInfoResult{}, errors.New("no payout")
	}
	return api.OrderInfoResult{TxID: p.payout, ReceiveAmount: 0.015, InternalStatus: api.OrderStatusCompleted}, nil
}

func simnetCheck(t *testing.T) func(error) {
	return func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
}

func exchangeNodes(t *testing.T) (context.Context, *dcrdtest.Harness, *rpctest.Harness) {
	t.Helper()
	check := simnetCheck(t)
	dbin, bbin := os.Getenv("CP_SIMNET_DCRD"), os.Getenv("CP_SIMNET_BTCD")
	if dbin == "" || bbin == "" {
		t.Skip("set CP_SIMNET_DCRD and CP_SIMNET_BTCD")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	t.Cleanup(cancel)
	params := chaincfg.SimNetParams()
	dcrdtest.SetPathToDCRD(dbin)
	d, err := dcrdtest.New(t, params, nil, []string{"--txindex"})
	check(err)
	t.Cleanup(func() { d.TearDownInTest(t) })
	check(d.SetUp(ctx, true, 8))
	btcParams := &btcchain.SimNetParams
	b, err := rpctest.New(btcParams, nil, []string{"--nodnsseed", "--noonion", "--txindex"}, bbin)
	check(err)
	t.Cleanup(func() {
		if err := b.TearDown(); err != nil {
			t.Error(err)
		}
	})
	check(b.SetUp(true, 220))

	return ctx, d, b
}

func TestFundedExchangeSimnet(t *testing.T) {
	ctx, d, b := exchangeNodes(t)
	check := simnetCheck(t)
	params := chaincfg.SimNetParams()
	btcParams := &btcchain.SimNetParams
	root := t.TempDir()
	s, err := NewService(root, "simulation")
	check(err)
	defer func() {
		if s != nil {
			s.Close()
		}
	}()
	request := func(method string, p object) object {
		t.Helper()
		data, err := json.Marshal(p)
		check(err)
		return callForResult[object](t, s, "sim", method, string(data))
	}
	const pass = "temporary simnet test"
	create := func(asset, peer string) int {
		t.Helper()
		wallet := request("createWallet", object{"asset": asset, "name": asset, "passphrase": pass, "seedWordCount": 12})
		id := int(wallet["id"].(float64))
		s.manager.WalletWithID(id).SaveUserConfigValue(w.SpvPersistentPeerAddressesConfigKey, peer)
		return id
	}
	from, to := create("DCR", d.P2PAddress()), create("BTC", b.P2PAddress())
	s.Close()
	s, err = NewService(root, "simulation")
	check(err)
	call(t, s, "open", "openWallets", "{}")
	wait := func(desc string, ready func() bool) {
		t.Helper()
		deadline := time.Now().Add(45 * time.Second)
		for time.Now().Before(deadline) && ctx.Err() == nil {
			if ready() {
				return
			}
			time.Sleep(250 * time.Millisecond)
		}
		t.Fatal("timed out waiting for", desc)
	}
	address := func(id int) string {
		t.Helper()
		acct := object{"walletId": id, "accountNumber": 0}
		request("setWalletAutoSync", object{"walletId": id, "enabled": true})
		wait("sync", func() bool { return request("walletActivity", acct)["synced"] == true })
		return request("receiveAddress", acct)["address"].(string)
	}
	refund, destination := address(from), address(to)
	addr, err := stdaddr.DecodeAddress(refund, params)
	check(err)
	_, script := addr.PaymentScript()
	_, err = d.SendOutputs(ctx, []*wire.TxOut{wire.NewTxOut(20000000, script)}, 20)
	check(err)
	_, err = d.Node.Generate(ctx, 3)
	check(err)
	wait("DCR funding", func() bool { return request("walletOverview", object{"walletId": from})["spendable"] == "0.2 DCR" })

	// Public exchange calls must remain disabled outside Mainnet.
	request("setPreference", object{"name": "Exchange API", "enabled": true})
	rejected(t, s, "exchangeCreate", "{}")
	deposit, err := d.NewAddress(ctx)
	check(err)
	provider := &simExchange{deposit: deposit.String()}
	service := s.manager.InstantSwap
	quote, err := service.GetExchangeRateInfo(provider, api.ExchangeRateRequest{From: "DCR", To: "BTC", Amount: 0.15})
	check(err)
	order, err := service.CreateOrder(provider, swap.Order{
		Server: "simnet", SourceWalletID: from, DestinationWalletID: to,
		FromCurrency: "DCR", ToCurrency: "BTC", InvoicedAmount: 0.15,
		Signature: quote.Signature, RefundAddress: refund, DestinationAddress: destination,
	})
	check(err)
	if order.Status != api.OrderStatusWaitingForDeposit || order.OrderedAmount != quote.EstimatedAmount || order.DestinationAddress != destination {
		t.Fatal("incorrect initial order")
	}

	plan := object{"walletId": from, "accountNumber": 0, "amount": "0.15", "address": order.DepositAddress}
	plan["draft"] = request("sendPrepare", plan)["draft"]
	plan["passphrase"] = pass
	receipt := request("sendBroadcast", plan)
	hash, err := chainhash.NewHashFromStr(receipt["hash"].(string))
	check(err)
	_, err = d.Node.Generate(ctx, 2)
	check(err)
	mined, err := d.Node.GetRawTransactionVerbose(ctx, hash)
	check(err)
	tx, err := d.Node.GetRawTransaction(ctx, hash)
	check(err)
	_, expected := deposit.PaymentScript()
	var paid int64
	for _, out := range tx.MsgTx().TxOut {
		if bytes.Equal(out.PkScript, expected) {
			paid += out.Value
		}
	}
	if mined.Confirmations < 1 || paid != 15000000 {
		t.Fatal("incorrect or unconfirmed provider deposit", paid)
	}

	// Release the payout only after independently verifying the DCR deposit.
	target, err := btcutil.DecodeAddress(order.DestinationAddress, btcParams)
	check(err)
	if !target.IsForNet(btcParams) {
		t.Fatal("wrong payout network")
	}
	payoutScript, err := txscript.PayToAddrScript(target)
	check(err)
	payout, err := b.SendOutputs([]*btcwire.TxOut{btcwire.NewTxOut(1500000, payoutScript)}, 10)
	check(err)
	_, err = b.Client.Generate(7)
	check(err)
	wait("BTC payout", func() bool { return request("walletOverview", object{"walletId": to})["spendable"] == "0.01500000 BTC" })
	provider.payout = payout.String()
	_, err = service.GetOrderInfo(provider, order.UUID)
	check(err)
	// Reopen the database and check the same representation Flutter reads.
	s.Close()
	s, err = NewService(root, "simulation")
	check(err)
	call(t, s, "open", "openWallets", "{}")
	history := request("exchangeHistory", object{})
	rows, _ := history["orders"].([]any)
	if history["enabled"] != false || len(rows) != 1 {
		t.Fatal("unexpected exchange history", history)
	}
	row, _ := rows[0].(object)
	if row["id"] != order.UUID || row["completed"] != true || row["txid"] != payout.String() ||
		row["receive"] != quote.EstimatedAmount || row["refund"] != refund ||
		row["destination"] != destination || row["address"] != deposit.String() {
		t.Fatal("incorrect saved order", row)
	}
	t.Logf("confirmed DCR deposit %s and BTC payout %s", hash, payout)
}
