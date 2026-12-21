<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';

// "Location" and "Contact" rows of the attachment menu and of the phone "+" menu.
defineProps({
  // The 24-hour window is closed: the rows stay, with the reason.
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['location', 'contact']);

const { t } = useI18n();
const { can } = usePolicy();

const canSeeContacts = computed(() => can('contact_view'));
</script>

<template>
  <button
    type="button"
    role="menuitem"
    class="reply-tools-menu-item"
    :disabled="disabled"
    data-testid="share-location"
    @click="emit('location')"
  >
    <span class="i-lucide-map-pin size-4 shrink-0" aria-hidden="true" />
    {{ t('SHARE_IN_CHAT.LOCATION') }}
  </button>
  <button
    v-if="canSeeContacts"
    type="button"
    role="menuitem"
    class="reply-tools-menu-item"
    :disabled="disabled"
    data-testid="share-contact"
    @click="emit('contact')"
  >
    <span class="i-lucide-contact size-4 shrink-0" aria-hidden="true" />
    {{ t('SHARE_IN_CHAT.CONTACT') }}
  </button>
  <p
    v-if="disabled"
    class="px-3 pb-2 mb-0 text-xs text-n-slate-11 max-w-60"
    data-testid="share-window-closed"
  >
    {{ t('SHARE_IN_CHAT.WINDOW_CLOSED') }}
  </p>
</template>
