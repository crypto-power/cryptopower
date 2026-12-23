//go:build !btcmixing

package btc

type mixSession struct{}

func (*Asset) StopBitcoinMixer() {}

func (asset *Asset) startChainClient() error { return asset.chainClient.Start() }
