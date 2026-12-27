import { vpnExtension, VpnExtensionAbility } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import lkzboxNative from 'liblkzbox_napi.so';

const LOG_DOMAIN = 0x2026;
const LOG_TAG = 'LkzBoxVpn';

/**
 * HarmonyOS 7 (HarmonyOS NEXT / API 12+) 系统 VPN 扩展能力。
 * 负责创建系统 TUN 虚拟网卡，并通过 NAPI 桥接将配置传入 Go 编译的 FlowTLS sing-box (liblkzbox.so)。
 */
export default class LkzBoxVpnExtension extends VpnExtensionAbility {
  private vpnConn: vpnExtension.VpnConnection | null = null;

  async onCreate(want: Want): Promise<void> {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'LkzBoxVpnExtension onCreate');
    const configJson = (want.parameters?.['config'] as string) ?? '';
    if (!configJson) {
      hilog.error(LOG_DOMAIN, LOG_TAG, '启动失败：缺少 sing-box 配置');
      return;
    }

    try {
      this.vpnConn = vpnExtension.createVpnConnection(this.context);
      const vpnConfig: vpnExtension.VpnConfig = {
        addresses: [
          {
            address: { address: '172.19.0.1', family: 1 },
            prefixLength: 30,
          },
        ],
        mtu: 1400,
        dnsAddresses: ['1.1.1.1'],
        trustedApplications: [],
        blockedApplications: ['com.lkzbox.app'],
      };

      const tunFd = await this.vpnConn.create(vpnConfig);
      hilog.info(LOG_DOMAIN, LOG_TAG, 'HarmonyOS TUN 已建立, fd=%{public}d', tunFd);

      const errMsg: string = lkzboxNative.startCore(configJson);
      if (errMsg && errMsg.length > 0) {
        hilog.error(LOG_DOMAIN, LOG_TAG, '启动 FlowTLS 核心失败: %{public}s', errMsg);
      }
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, '创建 HarmonyOS VPN 异常: %{public}s', JSON.stringify(err));
    }
  }

  onDestroy(): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'LkzBoxVpnExtension onDestroy');
    lkzboxNative.stopCore();
    if (this.vpnConn) {
      this.vpnConn.destroy();
      this.vpnConn = null;
    }
  }
}
