<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { usePendingRule } from 'dashboard/composables/usePendingRule';
import { useFunctionKeys } from 'dashboard/composables/useFunctionKeys';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import NextButton from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import WhatsappCallButton from 'dashboard/components/whatsappVoiceCall/WhatsappCallButton.vue';
import TwilioCallButton from 'dashboard/components/twilioVoiceCall/TwilioCallButton.vue';
import ConversationVideoCallButton from 'dashboard/components/conversationVideoCall/ConversationVideoCallButton.vue';

// The only call button of the conversation header: the agent picks voice or video in the
// menu. Each kind of call keeps its own dialog; this component only opens the chosen one.
const props = defineProps({
  conversation: { type: Object, required: true },
  inbox: { type: Object, default: () => ({}) },
  contact: { type: Object, default: () => ({}) },
  // Phone header: the icon alone, with the menu opening towards the start of the line.
  compact: { type: Boolean, default: false },
  // Only the phone icon, the label is the accessible name. Below `xl` the menu starts with the
  // line of buttons (its positioned parent), so it also fits in a very narrow column.
  iconOnly: { type: Boolean, default: false },
});

const { t } = useI18n();
const { isModuleOn } = useAccountModules();
const { can } = usePolicy();
const { waitsToBeTaken } = usePendingRule();

const whatsappCall = ref(null);
const phoneCall = ref(null);
const videoCall = ref(null);
const isOpen = ref(false);
const menuButton = ref(null);

const whatsappEnabled = computed(
  () =>
    isModuleOn(FEATURE_FLAGS.WHATSAPP_CALLS) &&
    isModuleOn(FEATURE_FLAGS.WHATSAPP_OUTBOUND_CALLS)
);

// Nothing of a call is sent to the customer before a person takes the conversation.
const mustTake = computed(() => waitsToBeTaken(props.conversation));

const isVoiceInbox = computed(
  () => props.inbox?.channel_type === INBOX_TYPES.TWILIO_VOICE
);

const menuItems = computed(() => {
  const hasWhatsapp = !!whatsappCall.value?.visible;
  const hasPhone = !!phoneCall.value?.visible;
  const items = [];
  if (hasWhatsapp) {
    items.push({
      action: 'whatsapp',
      value: 'whatsapp',
      icon: 'i-ph-phone',
      label: hasPhone
        ? t('CONVERSATION.HEADER.CALL_MENU.VOICE_WHATSAPP')
        : t('CONVERSATION.HEADER.CALL_MENU.VOICE'),
      disabled: whatsappCall.value.busy,
    });
  }
  if (hasPhone) {
    items.push({
      action: 'phone',
      value: 'phone',
      icon: 'i-ph-phone-call',
      // Outside a voice inbox the call leaves by another number, so it says so.
      label: isVoiceInbox.value
        ? t('CONVERSATION.HEADER.CALL_MENU.VOICE')
        : t('CONVERSATION.HEADER.CALL_MENU.VOICE_PHONE'),
      disabled: phoneCall.value.busy,
    });
  }
  items.push({
    action: 'video',
    value: 'video',
    icon: 'i-ph-video-camera',
    label: t('CONVERSATION.HEADER.CALL_MENU.VIDEO'),
  });
  return items;
});

const close = () => {
  isOpen.value = false;
};

const focusButton = () => menuButton.value?.$el?.focus();

const closeWithKeyboard = () => {
  if (!isOpen.value) return;
  close();
  focusButton();
};

// F10 only opens the menu: the call starts when the agent picks voice or video.
useFunctionKeys({
  F10: () => {
    if (!can('call_make')) return;
    isOpen.value = true;
    focusButton();
  },
});

const startCall = ({ action }) => {
  close();
  // The chosen option leaves the page: from the button, the dialog gives the focus back to it.
  focusButton();
  const calls = { whatsapp: whatsappCall, phone: phoneCall, video: videoCall };
  calls[action].value?.open();
};
</script>

<template>
  <div
    v-if="can('call_make')"
    v-on-clickaway="close"
    class="flex items-center"
    :class="iconOnly ? 'xl:relative' : 'relative'"
    @keydown.esc="closeWithKeyboard"
  >
    <NextButton
      v-if="compact || iconOnly"
      ref="menuButton"
      icon="i-ph-phone"
      color="slate"
      size="sm"
      variant="ghost"
      aria-haspopup="menu"
      :aria-label="t('CONVERSATION.HEADER.CALL_MENU.BUTTON')"
      :aria-expanded="isOpen"
      data-test-id="call-menu-button"
      @click="isOpen = !isOpen"
    />
    <NextButton
      v-else
      ref="menuButton"
      icon="i-ph-phone"
      color="slate"
      size="sm"
      variant="faded"
      aria-haspopup="menu"
      :aria-expanded="isOpen"
      data-test-id="call-menu-button"
      @click="isOpen = !isOpen"
    >
      <span>{{ t('CONVERSATION.HEADER.CALL_MENU.BUTTON') }}</span>
      <span class="i-lucide-chevron-down size-3.5 shrink-0" />
    </NextButton>
    <DropdownMenu
      v-if="isOpen"
      :menu-items="menuItems"
      class="mt-1 top-full w-max"
      :class="
        compact
          ? 'ltr:right-0 rtl:left-0'
          : 'ltr:left-0 rtl:right-0 xl:ltr:left-auto xl:rtl:right-auto xl:ltr:right-0 xl:rtl:left-0'
      "
      data-test-id="call-menu"
      @action="startCall"
    />
    <WhatsappCallButton
      v-if="whatsappEnabled"
      ref="whatsappCall"
      :conversation-id="conversation.id"
      :inbox="inbox"
      :contact="contact"
      :messages="conversation.messages"
      :must-take="mustTake"
    />
    <TwilioCallButton
      ref="phoneCall"
      :conversation-id="conversation.id"
      :inbox="inbox"
      :contact="contact"
    />
    <ConversationVideoCallButton
      ref="videoCall"
      :conversation-id="conversation.id"
      :contact-name="contact?.name || ''"
      :can-reply="conversation.can_reply !== false"
      :must-take="mustTake"
    />
  </div>
</template>
