<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';

// "Transferir": the agents of the call's inbox. Only who is online and not on
// another call can be chosen; the server checks it again.
const props = defineProps({
  callId: { type: Number, required: true },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['select', 'loaded']);

const { t } = useI18n();
const agents = ref([]);
const loading = ref(true);
const failed = ref(false);

const canReceive = agent =>
  agent.availability_status === 'online' && !agent.busy;

const statusLabel = agent => {
  if (agent.busy) return t('TWILIO_VOICE_CALL.TRANSFER.ON_CALL');
  if (agent.availability_status === 'online') {
    return t('TWILIO_VOICE_CALL.TRANSFER.ONLINE');
  }
  return agent.availability_status === 'busy'
    ? t('TWILIO_VOICE_CALL.TRANSFER.BUSY')
    : t('TWILIO_VOICE_CALL.TRANSFER.OFFLINE');
};

onMounted(async () => {
  try {
    const { data } = await TwilioVoiceCallsAPI.transferTargets(props.callId);
    agents.value = data?.payload || [];
  } catch {
    failed.value = true;
  } finally {
    loading.value = false;
    emit('loaded');
  }
});
</script>

<template>
  <div class="flex flex-col gap-2" data-test-id="twilio-transfer-panel">
    <p class="text-xs font-medium text-n-slate-11 mb-0">
      {{ t('TWILIO_VOICE_CALL.TRANSFER.TITLE') }}
    </p>
    <p v-if="loading" class="text-sm text-n-slate-11 mb-0">
      {{ t('TWILIO_VOICE_CALL.TRANSFER.LOADING') }}
    </p>
    <p v-else-if="failed" class="text-sm text-n-ruby-11 mb-0">
      {{ t('TWILIO_VOICE_CALL.TRANSFER.LOAD_ERROR') }}
    </p>
    <p
      v-else-if="!agents.length"
      class="text-sm text-n-slate-11 mb-0"
      data-test-id="twilio-transfer-empty"
    >
      {{ t('TWILIO_VOICE_CALL.TRANSFER.EMPTY') }}
    </p>
    <ul v-else class="flex flex-col gap-1 max-h-52 overflow-y-auto">
      <li v-for="agent in agents" :key="agent.id">
        <button
          type="button"
          :disabled="disabled || !canReceive(agent)"
          class="flex w-full items-center gap-2 rounded-lg p-2 min-h-11 text-start bg-n-alpha-2 enabled:hover:bg-n-alpha-3 disabled:opacity-60 disabled:cursor-not-allowed transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
          :data-test-id="`twilio-transfer-agent-${agent.id}`"
          @click="emit('select', agent)"
        >
          <Avatar
            :name="agent.name"
            :src="agent.thumbnail"
            :size="28"
            rounded-full
          />
          <span class="flex-1 min-w-0">
            <span class="block text-sm text-n-slate-12 break-words">
              {{ agent.name }}
            </span>
            <span
              class="block text-xs"
              :class="canReceive(agent) ? 'text-n-teal-11' : 'text-n-slate-11'"
            >
              {{ statusLabel(agent) }}
            </span>
          </span>
        </button>
      </li>
    </ul>
  </div>
</template>
