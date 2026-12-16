"""Check the actual flattened tree. No kernel checkout or Python bindings required."""
from pathlib import Path
from struct import pack, unpack_from
import sys


def read_fdt(blob):
    magic, size, pos, strings = unpack_from('>4I', blob)
    if magic != 0xd00dfeed or size != len(blob):
        raise ValueError('Invalid DTB header')
    nodes, path = {}, []
    while pos < size:
        token, = unpack_from('>I', blob, pos)
        pos += 4
        if token == 1:  # FDT_BEGIN_NODE
            end = blob.index(b'\0', pos)
            path.append(blob[pos:end].decode())
            nodes['/'.join(path) or '/'] = {}
            pos = (end + 4) & ~3
        elif token == 2:
            path.pop()
        elif token == 3:  # FDT_PROP
            length, offset = unpack_from('>II', blob, pos)
            name = blob[strings + offset:blob.index(b'\0', strings + offset)].decode()
            pos += 8
            nodes['/'.join(path) or '/'][name] = blob[pos:pos + length]
            pos = (pos + length + 3) & ~3
        elif token == 9 and not path:
            return nodes
        elif token != 4:  # FDT_NOP
            raise ValueError(f'Unexpected FDT token {token}')
    raise ValueError('Incomplete DTB')


def validate(nodes):
    def path(label):
        if label.startswith('/'):
            return label
        return nodes['/__symbols__'][label].rstrip(b'\0').decode()

    def ref(label):
        return nodes[path(label)]['phandle']

    def check(label, prop, *values):
        expected = b''.join(v.encode() + b'\0' if isinstance(v, str) else
                            pack('>I', v) if isinstance(v, int) else v for v in values)
        actual = nodes[path(label)].get(prop)
        if actual != expected:
            raise ValueError(f'{label}.{prop}: expected {expected!r}, got {actual!r}')

    check('/', 'compatible', 'liontron,rk3588-d3588', 'rockchip,rk3588')
    for label in '''gpu_panthor gmac1 sdio sdhci sdmmc uart0 uart2 uart3 uart7 uart8 uart9
            i2c6 i2c7 spi2 sata0 pcie2x1l0 usbdrd3_0 usbdrd3_1 usbdrd_dwc3_0 usbdrd_dwc3_1
            hdmi0 hdmi1 hdptxphy0 hdptxphy1 hdmi0_in_vp0 hdmi1_in_vp1 hdmi0_sound hdmi1_sound
            i2s0_8ch i2s5_8ch i2s6_8ch vop vop_mmu mpp_srv rkvdec_ccu rkvdec0 rkvdec1
            rkvdec0_mmu rkvdec1_mmu av1d av1d_mmu vdpu vdpu_mmu rga3_core0 rga3_core1
            rga3_0_mmu rga3_1_mmu rga2'''.split():
        check(label, 'status', 'okay')
    check('gpu', 'status', 'disabled')
    check('fiq_debugger', 'status', 'disabled')
    check('gpu_panthor', 'compatible', 'rockchip,rk3588-mali', 'arm,mali-valhall-csf')
    check('gpu_panthor', 'mali-supply', ref('vdd_gpu_s0'))
    check('/thermal-zones/soc-thermal/cooling-maps/map3', 'cooling-device', ref('gpu_panthor'), 0xffffffff, 0xffffffff)
    check('gmac1', 'snps,reset-gpio', ref('gpio3'), 15, 1)
    check('gmac1', 'snps,reset-delays-us', 0, 20000, 100000)
    check('gmac1', 'phy-handle', ref('rgmii_phy1'))
    check('gmac1', 'phy-mode', 'rgmii-rxid')
    check('gmac1', 'tx_delay', 56)
    check('/aliases', 'serial4', '/serial@febc0000')
    check('/aliases', 'serial9', '/serial@feb70000')
    check('/aliases', 'rtc0', '/i2c@fec80000/rtc@51')
    check('/aliases', 'i2c6', '/i2c@fec80000')
    check('hym8563', 'compatible', 'haoyu,hym8563')
    check('sdio', 'max-frequency', 25000000)
    check('sdio', 'mmc-pwrseq', ref('sdio_pwrseq'))
    check('sdio_pwrseq', 'reset-gpios', ref('gpio1'), 8, 1)
    for i in range(2):
        check(f'usbdrd_dwc3_{i}', 'dr_mode', 'host')
        check(f'hdmi{i}_sound', 'rockchip,codec', ref(f'hdmi{i}'))
        check(f'hdmi{i}_sound', 'rockchip,cpu', ref(f'i2s{5+i}_8ch'))
        check(f'rkvdec{i}', 'iommus', ref(f'rkvdec{i}_mmu'))
        check(f'rga3_core{i}', 'iommus', ref(f'rga3_{i}_mmu'))


if __name__ == '__main__':
    validate(read_fdt(Path(sys.argv[1]).read_bytes()))
    print('BSP DTB bindings passed')
