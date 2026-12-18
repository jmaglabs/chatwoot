<script>
import { defineComponent, h } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { CHANNEL_CARD_MODULES } from 'dashboard/helper/accountModules';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Facebook from './channels/Facebook.vue';
import Website from './channels/Website.vue';
import Twitter from './channels/Twitter.vue';
import Api from './channels/Api.vue';
import Email from './channels/Email.vue';
import Sms from './channels/Sms.vue';
import Whatsapp from './channels/Whatsapp.vue';
import Line from './channels/Line.vue';
import Telegram from './channels/Telegram.vue';
import Instagram from './channels/Instagram.vue';
import Tiktok from './channels/Tiktok.vue';
import TwilioVoice from './channels/TwilioVoice.vue';

const channelViewList = {
  facebook: Facebook,
  website: Website,
  twitter: Twitter,
  api: Api,
  email: Email,
  sms: Sms,
  whatsapp: Whatsapp,
  line: Line,
  telegram: Telegram,
  instagram: Instagram,
  tiktok: Tiktok,
  twilio_voice: TwilioVoice,
};

export default defineComponent({
  name: 'NewChannelView',
  props: {
    channelName: {
      type: String,
      required: true,
    },
  },
  setup() {
    const { t } = useI18n();
    const { isModuleOn } = useAccountModules();
    return { t, isModuleOn };
  },
  render() {
    const ChannelComponent = channelViewList[this.channelName];
    if (!ChannelComponent) return null;

    // A direct link to a channel turned off in Super Admin > Recursos.
    const flags = CHANNEL_CARD_MODULES[this.channelName] || [];
    if (flags.length && !flags.some(flag => this.isModuleOn(flag))) {
      const message = this.t('ACCOUNT_MODULES.RESOURCE_OFF.CREATE', {
        module: this.t(`ACCOUNT_MODULES.NAMES.${flags[0]}`),
      });
      return h('div', { class: 'col-span-6 w-full p-6' }, [
        h(
          Banner,
          { color: 'amber', 'data-test-id': 'channel-resource-off' },
          () => h('span', { class: 'min-w-0 break-words' }, message)
        ),
      ]);
    }
    return h(ChannelComponent);
  },
});
</script>
