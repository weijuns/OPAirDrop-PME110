import com.tlsu.oshareairdrop.DiscoveryChannels;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public final class DiscoveryChannelsTest {
    public static void main(String[] args) {
        List<Integer> fallback = List.of(6);
        for (int freq : new int[]{2412, 2437, 2447, 2484}) {
            check(DiscoveryChannels.channelForFrequency(freq) == 149);
        }
        for (int freq : new int[]{5180, 5200, 5500, 5745, 5785, 5805, 5925, 5955, 6115, 7115, 7125}) {
            check(DiscoveryChannels.channelForFrequency(freq) == 6);
        }
        for (int freq : new int[]{0, 2399, 2485, 5149, 7126, 9000}) {
            check(DiscoveryChannels.channelForFrequency(freq) == 149);
        }
        check(DiscoveryChannels.resolveChannel(5785, 149) == 6);
        check(DiscoveryChannels.resolveChannel(2437, 6) == 149);
        check(DiscoveryChannels.resolveChannel(0, 6) == 6);
        check(DiscoveryChannels.resolveChannel(0, 149) == 149);
        check(DiscoveryChannels.resolveChannel(0, 0) == 149);
        // 5 GHz SoftAP always forces AWDL to Ch 6 regardless of STA band or prior active channel.
        check(DiscoveryChannels.resolveChannel(2437, true, 149) == 6);
        check(DiscoveryChannels.resolveChannel(5785, true, 149) == 6);
        check(DiscoveryChannels.resolveChannel(0, true, 149) == 6);
        check(DiscoveryChannels.resolveChannel(2437, false, 6) == 149);

        // Verify MTK-safe StartMoseyConfig protobuf encoding & sanitization.
        Map<Integer, Integer> cfg6 = parseVarints(DiscoveryChannels.buildStartMoseyConfig(6, 5785));
        check(cfg6.get(1) == 1);      // is_dbs_supported
        check(cfg6.get(2) == 5785);   // sta_channel_freq
        check(cfg6.get(3) == 0);      // daemon_amsdu = false
        check(cfg6.get(6) == 1);      // rate_adaptation = true
        check(cfg6.get(7) == 0);      // maxAmsduSizeMode = ReceiverCapability
        check(!cfg6.containsKey(9));  // Mhz20 omitted (default 0)
        check(cfg6.get(14) == 8);     // min_slots_per_channel = 8 for Ch 6
        check(cfg6.get(16) == 12);    // min_px_slots_in_master_sync_state

        Map<Integer, Integer> cfg149 = parseVarints(DiscoveryChannels.buildStartMoseyConfig(149, 2437));
        check(cfg149.get(1) == 1);
        check(cfg149.get(2) == 2437);
        check(cfg149.get(3) == 0);    // daemon_amsdu = false
        check(cfg149.get(7) == 0);    // maxAmsduSizeMode = ReceiverCapability
        check(cfg149.get(9) == 2);    // Mhz80 for Ch 149
        check(cfg149.get(14) == 4);   // min_slots_per_channel = 4 for Ch 149

        // Sanitizer overrides stock daemon_amsdu=1 (field 3) and Jumbo=2 (field 7) via last-field-wins.
        byte[] stockWithAmsdu = new byte[]{0x08, 0x01, 0x18, 0x01, 0x38, 0x02};
        Map<Integer, Integer> sanitized = parseVarints(
                DiscoveryChannels.sanitizeStartMoseyConfig(stockWithAmsdu, 149, 2437));
        check(sanitized.get(1) == 1);
        check(sanitized.get(3) == 0);
        check(sanitized.get(7) == 0);

        for (String mode : List.of("", "coexist", "wrong"))
            check(DiscoveryChannels.select(mode,5745,true,fallback) == fallback);
        check(DiscoveryChannels.select("same149",5745,true,fallback).equals(List.of(149)));
        check(DiscoveryChannels.select("cross5g",5200,true,fallback).equals(List.of(6)));
        check(DiscoveryChannels.select("auto",2437,true,fallback,6).equals(List.of(6)));
        check(DiscoveryChannels.select("auto",5785,true,fallback,149).equals(List.of(149)));
        check(DiscoveryChannels.select("auto",5785,true,fallback,44).equals(List.of(6)));
        for (int freq : new int[]{2412,2447,2484}) {
            check(DiscoveryChannels.select("auto",freq,true,fallback).equals(List.of(149)));
            check(DiscoveryChannels.select("auto",freq,false,fallback) == fallback);
        }
        for (int freq : new int[]{5180,5200,5500,5745,5785,5805,5925,5955,7115,7125}) {
            check(DiscoveryChannels.select("auto",freq,true,fallback).equals(List.of(6)));
            check(DiscoveryChannels.select("auto",freq,false,fallback) == fallback);
        }
        for (int freq : new int[]{0,2399,2485,5149,7126,9000})
            check(DiscoveryChannels.select("auto",freq,true,fallback) == fallback);
        check(DiscoveryChannels.select("auto",5805,true,List.of(6,44)).equals(List.of(6)));
        check(DiscoveryChannels.select("auto",5805,true,List.of()).isEmpty());
        check(DiscoveryChannels.select("auto",5805,true,null) == null);
        for (int freq : new int[]{2447,5180,0}) {
            check(DiscoveryChannels.select("same149",freq,true,fallback) == fallback);
            check(DiscoveryChannels.select("cross5g",freq,true,fallback) == fallback);
        }
        check(DiscoveryChannels.select("same149",5745,false,fallback) == fallback);
        check(DiscoveryChannels.select("same149",5745,true,List.of()).isEmpty());
        check(DiscoveryChannels.select("same149",5745,true,null) == null);
        System.out.println("DiscoveryChannels: opposite-band, 5GHz SoftAP, MTK-safe StartMoseyConfig tests passed");
    }

    private static Map<Integer, Integer> parseVarints(byte[] data) {
        Map<Integer, Integer> out = new HashMap<>();
        int i = 0;
        while (i < data.length) {
            int tag = 0, shift = 0;
            while (true) {
                int b = data[i++] & 0xff;
                tag |= (b & 0x7f) << shift;
                if ((b & 0x80) == 0) break;
                shift += 7;
            }
            int field = tag >>> 3, wire = tag & 7;
            if (wire == 0) {
                int val = 0; shift = 0;
                while (true) {
                    int b = data[i++] & 0xff;
                    val |= (b & 0x7f) << shift;
                    if ((b & 0x80) == 0) break;
                    shift += 7;
                }
                out.put(field, val);
            } else if (wire == 2) {
                int len = 0; shift = 0;
                while (true) {
                    int b = data[i++] & 0xff;
                    len |= (b & 0x7f) << shift;
                    if ((b & 0x80) == 0) break;
                    shift += 7;
                }
                i += len;
            } else {
                throw new AssertionError("unexpected wire type " + wire);
            }
        }
        return out;
    }

    private static void check(boolean v) { if (!v) throw new AssertionError(); }
}
