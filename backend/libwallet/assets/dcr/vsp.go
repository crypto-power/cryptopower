package dcr

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"time"

	"decred.org/dcrwallet/v5/wallet"
	sharedW "github.com/crypto-power/cryptopower/libwallet/assets/wallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	vspdClient "github.com/decred/vspd/client/v3"
	vspd "github.com/decred/vspd/types/v2"
)

const (
	defaultVSPsURL = "https://api.decred.org/?c=vsp"
)

// VSPClient loads or creates a VSP client instance for the specified host.
func (asset *Asset) VSPClient(account int32, host string, pubKey []byte) (*wallet.VSPClient, error) {
	if !asset.WalletOpened() {
		return nil, utils.ErrDCRNotInitialized
	}

	asset.vspMu.Lock()
	defer asset.vspMu.Unlock()
	// Fee and change policy belongs to the selected account. Never reuse
	// a client configured for a different account or server key.
	if account == -1 && asset.IsTicketBuyerAccountSet() {
		account = asset.AutoTicketsBuyerConfig().PurchaseAccount
	}
	cacheKey := fmt.Sprintf("%s|%d|%x", host, account, pubKey)
	if client, ok := asset.vspClients[cacheKey]; ok {
		return client, nil
	}

	client, err := asset.createVspClient(account, host, pubKey)
	if err != nil {
		return nil, err
	}

	asset.vspClients[cacheKey] = client
	return client, nil
}

func (asset *Asset) createVspClient(account int32, host string, pubKey []byte) (*wallet.VSPClient, error) {
	cfg := wallet.VSPClientConfig{
		URL:    host,
		PubKey: base64.StdEncoding.EncodeToString(pubKey),
	}

	// The -1 sentinel is used for lookup-only operations on existing
	// tickets. Purchases always provide an explicit account.
	cfg.Policy = &wallet.VSPPolicy{
		MaxFee:     0.2e8,
		FeeAcct:    uint32(account),
		ChangeAcct: uint32(account),
	}

	return asset.Internal().DCR.NewVSPClient(cfg, log, nil)
}

// KnownVSPs returns a list of known VSPs. This list may be updated by calling
// ReloadVSPList. This method is safe for concurrent access.
func (asset *Asset) KnownVSPs() []*VSP {
	asset.vspMu.RLock()
	defer asset.vspMu.RUnlock()
	return asset.vsps
}

// SaveVSP marks a VSP as known and will be susbequently included as part of
// known VSPs.
func (asset *Asset) SaveVSP(host string) (err error) {
	// check if host already exists
	vspDbData := asset.getVSPDBData()
	for _, savedHost := range vspDbData.SavedHosts {
		if savedHost == host {
			return fmt.Errorf("duplicate host %s", host)
		}
	}

	// validate host network
	info, err := vspInfo(host)
	if err != nil {
		return err
	}

	if info.Network != asset.chainParams.Name {
		return fmt.Errorf("invalid net %s", info.Network)
	}

	vspDbData.SavedHosts = append(vspDbData.SavedHosts, host)
	asset.updateVSPDBData(vspDbData)

	asset.vspMu.Lock()
	asset.vsps = append(asset.vsps, &VSP{Host: host, VspInfoResponse: info})
	asset.vspMu.Unlock()

	return
}

// LastUsedVSP returns the host of the last used VSP, as saved by the
// SaveLastUsedVSP() method.
func (asset *Asset) LastUsedVSP() string {
	return asset.getVSPDBData().LastUsedVSP
}

// SaveLastUsedVSP saves the host of the last used VSP.
func (asset *Asset) SaveLastUsedVSP(host string) {
	vspDbData := asset.getVSPDBData()
	vspDbData.LastUsedVSP = host
	asset.updateVSPDBData(vspDbData)
}

type vspDbData struct {
	SavedHosts  []string
	LastUsedVSP string
}

func (asset *Asset) getVSPDBData() *vspDbData {
	vspDbData := new(vspDbData)
	_ = asset.ReadUserConfigValue(sharedW.KnownVSPsConfigKey, vspDbData)
	return vspDbData
}

func (asset *Asset) updateVSPDBData(data *vspDbData) {
	asset.SaveUserConfigValue(sharedW.KnownVSPsConfigKey, data)
}

// ReloadVSPList reloads the list of known VSPs.
// This method makes multiple network calls; should be called in a goroutine
// to prevent blocking the UI thread.
func (asset *Asset) ReloadVSPList(ctx context.Context) {
	if err := asset.RefreshProviders(ctx); err != nil {
		log.Debugf("VSP refresh: %v", err)
	}
}

// Keep the last usable list when the directory is temporarily unavailable.
// The directory names Testnet "testnet", signed providers use "testnet3".
func (asset *Asset) RefreshProviders(ctx context.Context) error {
	entries, err := defaultVSPs(ctx)
	found := make(map[string]*vspd.VspInfoResponse)
	for host, info := range entries {
		if info == nil || info.VspClosed || (info.Network != string(asset.NetType()) && info.Network != asset.chainParams.Name) {
			continue
		}
		u, e := url.Parse("https://" + host)
		if e != nil || u.Hostname() == "" || u.Host != host || u.User != nil {
			continue
		}
		// The small Testnet directory can include offline providers.
		if asset.NetType() == utils.Testnet {
			live, e := vspInfoContext(ctx, u.String())
			if e != nil || live.Network != asset.chainParams.Name || live.VspClosed {
				continue
			}
			info = live
		}
		found[u.String()] = info
	}
	for _, host := range asset.getVSPDBData().SavedHosts {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		info, e := vspInfoContext(ctx, host)
		if e == nil && info.Network == asset.chainParams.Name && !info.VspClosed {
			found[host] = info
		}
	}
	if ctx.Err() != nil {
		return ctx.Err()
	}
	if len(found) == 0 {
		if err != nil {
			return fmt.Errorf("VSP directory unavailable, try again later")
		}
		return fmt.Errorf("no available voting providers on %s", asset.NetType())
	}
	asset.vspMu.Lock()
	defer asset.vspMu.Unlock()
	asset.vsps = make([]*VSP, 0, len(found))
	for host, info := range found {
		asset.vsps = append(asset.vsps, &VSP{Host: host, VspInfoResponse: info})
	}
	return nil
}

func vspInfo(vspHost string) (*vspd.VspInfoResponse, error) {
	return vspInfoContext(context.Background(), vspHost)
}
func vspInfoContext(ctx context.Context, vspHost string) (*vspd.VspInfoResponse, error) {
	req := &utils.ReqConfig{Context: ctx, Timeout: 10 * time.Second,
		Method:    http.MethodGet,
		HTTPURL:   vspHost + "/api/v3/vspinfo",
		IsRetByte: true,
	}

	respBytes := []byte{}
	resp, err := utils.HTTPRequest(req, &respBytes)
	if err != nil {
		return nil, err
	}

	vspInfoResponse := new(vspd.VspInfoResponse)
	if err := json.Unmarshal(respBytes, vspInfoResponse); err != nil {
		return nil, err
	}

	// The signature verifier requires a correctly sized Ed25519 key.
	if len(vspInfoResponse.PubKey) != ed25519.PublicKeySize {
		return nil, fmt.Errorf("invalid VSP public key length")
	}
	// Validate server response.
	err = vspdClient.ValidateServerSignature(resp, respBytes, vspInfoResponse.PubKey)
	return vspInfoResponse, err
}

// defaultVSPs returns a list of known VSPs.
func defaultVSPs(ctx context.Context) (map[string]*vspd.VspInfoResponse, error) {
	var vspInfoResponse map[string]*vspd.VspInfoResponse
	req := &utils.ReqConfig{Context: ctx, Timeout: 10 * time.Second,
		Method:  http.MethodGet,
		HTTPURL: defaultVSPsURL,
	}

	if _, err := utils.HTTPRequest(req, &vspInfoResponse); err != nil {
		return nil, err
	}

	// The above API does not return the pubKeys for the VSPs.
	return vspInfoResponse, nil
}

// VerifiedProvider checks the user's selected directory entry against the
// provider's signed response. Directory entries can omit the public key.
func (asset *Asset) VerifiedProvider(selected *VSP) (*VSP, error) {
	if selected == nil || selected.VspInfoResponse == nil {
		return nil, fmt.Errorf("missing provider")
	}
	u, err := url.Parse(selected.Host)
	if err != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" || u.Path != "" {
		return nil, fmt.Errorf("invalid VSP host")
	}
	live, err := vspInfo(selected.Host)
	if err != nil {
		return nil, fmt.Errorf("could not verify VSP information, refresh providers or choose another VSP")
	}
	if err := checkProvider(selected, live, asset.chainParams.Name); err != nil {
		return nil, err
	}
	return &VSP{Host: selected.Host, VspInfoResponse: live}, nil
}

func checkProvider(selected *VSP, live *vspd.VspInfoResponse, network string) error {
	if live == nil || live.Network != network || live.VspClosed || len(live.PubKey) != ed25519.PublicKeySize {
		return fmt.Errorf("VSP is unavailable on this network")
	}
	if len(selected.PubKey) > 0 && !bytes.Equal(selected.PubKey, live.PubKey) {
		return fmt.Errorf("VSP key changed, refresh and review again")
	}
	if live.FeePercentage != selected.FeePercentage || live.FeePercentage < 0 || live.FeePercentage > 100 {
		return fmt.Errorf("VSP fee changed, refresh and review again")
	}
	return nil
}
