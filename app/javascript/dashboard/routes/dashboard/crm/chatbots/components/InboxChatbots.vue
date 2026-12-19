<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import InboxesAPI from 'dashboard/api/inboxes';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ROUTES } from '../helpers/constants';

// Chatbots that answer in one inbox (inbox settings, automation tab). An inbox
// can have several: their triggers choose which one starts. Each check is saved
// right away. A chatbot that is off or not published stays checked and does not
// answer. While the inbox uses an external bot the list is locked.
const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  locked: { type: Boolean, default: false },
});
const emit = defineEmits(['linkedCount', 'loaded']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const chatbots = ref([]);
const linkedIds = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const isSaving = ref(false);
const errorMessage = ref('');
// Bumped when a change is refused, so the checks redraw as they were.
const revision = ref(0);

watch(
  () => linkedIds.value.length,
  count => emit('linkedCount', count),
  { immediate: true }
);

const isLinked = chatbot => linkedIds.value.includes(chatbot.id);

const options = computed(() =>
  chatbots.value.map(chatbot => ({
    ...chatbot,
    to: accountScopedRoute(ROUTES.EDITOR, { chatbotId: chatbot.id }),
  }))
);

const show = payload => {
  chatbots.value = payload.chatbots || [];
  linkedIds.value = payload.chatbot_ids || [];
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await InboxesAPI.getChatbots(props.inboxId);
    show(data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
    // false when the list failed, so nobody reads it as "no chatbot here".
    emit('loaded', !hasError.value);
  }
};

const save = async ids => {
  errorMessage.value = '';
  try {
    const { data } = await InboxesAPI.updateChatbots(props.inboxId, ids);
    show(data.payload);
    return true;
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.message || t('CRM_CHATBOTS.ERROR');
    return false;
  }
};

const toggle = async (chatbot, checked) => {
  isSaving.value = true;
  const ids = checked
    ? [...linkedIds.value, chatbot.id]
    : linkedIds.value.filter(id => id !== chatbot.id);
  if (await save(ids)) {
    useAlert(t('CRM_CHATBOTS.INBOX.SAVED'));
  } else {
    revision.value += 1;
  }
  isSaving.value = false;
};

// No chatbot answers here any more (before another mode).
const unlinkAll = async () => {
  if (await save([])) return true;
  await load();
  return false;
};

defineExpose({ unlinkAll, reload: load });

onMounted(load);
</script>

<template>
  <section class="flex flex-col gap-3" data-testid="inbox-chatbots">
    <div class="flex flex-col gap-1">
      <h3 class="mb-0 text-heading-3 text-n-slate-12">
        {{ t('CRM_CHATBOTS.INBOX.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{ t('CRM_CHATBOTS.INBOX.DESC') }}
      </p>
    </div>
    <div v-if="isLoading" class="flex py-4">
      <Spinner />
    </div>
    <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_CHATBOTS.LOAD_ERROR') }}
    </p>
    <template v-else>
      <p
        v-if="!options.length"
        data-testid="inbox-chatbots-empty"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ t('CRM_CHATBOTS.INBOX.EMPTY') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="chatbot in options"
          :key="`${chatbot.id}-${revision}`"
          class="flex flex-col"
        >
          <label
            :data-testid="`inbox-chatbot-${chatbot.id}`"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <input
              type="checkbox"
              class="shrink-0"
              :checked="isLinked(chatbot)"
              :disabled="locked || isSaving"
              @change="toggle(chatbot, $event.target.checked)"
            />
            <span
              class="flex flex-col flex-1 min-w-0 gap-1 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
            >
              <span class="flex flex-col min-w-0">
                <span class="break-words">{{ chatbot.name }}</span>
                <span
                  v-if="chatbot.description"
                  class="text-xs break-words text-n-slate-11"
                >
                  {{ chatbot.description }}
                </span>
              </span>
              <span class="flex flex-wrap gap-1 shrink-0">
                <span
                  v-if="!chatbot.enabled"
                  data-testid="inbox-chatbot-off"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
                >
                  {{ t('CRM_CHATBOTS.INBOX.OFF') }}
                </span>
                <span
                  v-if="!chatbot.published"
                  data-testid="inbox-chatbot-draft"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-amber-3 text-n-amber-11"
                >
                  {{ t('CRM_CHATBOTS.STATUS.DRAFT') }}
                </span>
              </span>
            </span>
          </label>
          <!-- Out of the label: a click here must not check it. -->
          <router-link
            v-if="!chatbot.published && isLinked(chatbot)"
            data-testid="inbox-chatbot-open"
            :to="chatbot.to"
            class="self-start pb-2 text-xs font-medium underline ps-10 pe-3 text-n-slate-12"
          >
            {{ t('CRM_CHATBOTS.INBOX.NOT_LIVE') }}
          </router-link>
        </li>
      </ul>
      <p
        v-if="errorMessage"
        role="alert"
        data-testid="inbox-chatbots-error"
        class="mb-0 text-sm text-n-ruby-11"
      >
        {{ errorMessage }}
      </p>
      <router-link
        :to="accountScopedRoute(ROUTES.INDEX)"
        class="text-sm font-medium underline text-n-slate-12"
      >
        {{ t('CRM_CHATBOTS.INBOX.MANAGE') }}
      </router-link>
    </template>
  </section>
</template>
