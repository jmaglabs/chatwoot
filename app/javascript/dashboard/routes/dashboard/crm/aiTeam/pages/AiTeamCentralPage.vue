<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import {
  AiTeamSchedulesAPI,
  AiTeamThreadsAPI,
} from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiTeamChat from '../components/AiTeamChat.vue';
import AiTeamTabs from '../components/AiTeamTabs.vue';
import { apiError, upsertThread } from '../helpers';

// Central de IA: the chats of this person with the Equipe de IA and their
// daily schedules. The open chat is in the address (?conversa=), so a link
// or a reload keeps it.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const threads = ref([]);
const schedules = ref([]);
const listError = ref(false);

const threadId = computed(() => {
  const id = Number(route.query.conversa);
  return Number.isInteger(id) && id > 0 ? id : null;
});

const openThread = id => {
  const query = { ...route.query };
  if (id) query.conversa = String(id);
  else delete query.conversa;
  router.replace({ name: route.name, params: route.params, query });
};

const loadThreads = async () => {
  listError.value = false;
  try {
    const { data } = await AiTeamThreadsAPI.get();
    threads.value = data.payload || [];
  } catch (error) {
    listError.value = true;
  }
};

const loadSchedules = async () => {
  try {
    const { data } = await AiTeamSchedulesAPI.get();
    schedules.value = data.payload || [];
  } catch (error) {
    schedules.value = [];
  }
};

const onThread = thread => {
  threads.value = upsertThread(threads.value, thread);
  if (thread.id !== threadId.value) openThread(thread.id);
};

const onScheduled = schedule => {
  schedules.value = [
    schedule,
    ...schedules.value.filter(item => item.id !== schedule.id),
  ];
};

const toggleSchedule = async schedule => {
  try {
    const { data } = await AiTeamSchedulesAPI.update(schedule.id, {
      enabled: !schedule.enabled,
    });
    onScheduled(data);
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  }
};

const removeSchedule = async schedule => {
  try {
    await AiTeamSchedulesAPI.delete(schedule.id);
    schedules.value = schedules.value.filter(item => item.id !== schedule.id);
    useAlert(t('CRM_AI_TEAM.SCHEDULES.REMOVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  }
};

const threadTitle = thread => thread.title || t('CRM_AI_TEAM.UNTITLED');

onMounted(() => {
  loadThreads();
  loadSchedules();
});
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_TEAM.TITLE')"
    :description="t('CRM_AI_TEAM.DESCRIPTION')"
  >
    <template #tabs>
      <AiTeamTabs />
    </template>
    <div class="grid min-w-0 gap-4 lg:grid-cols-[16rem_minmax(0,1fr)]">
      <aside class="flex flex-col min-w-0 gap-4">
        <section class="flex flex-col min-w-0 gap-2">
          <Button
            icon="i-lucide-plus"
            size="sm"
            :label="t('CRM_AI_TEAM.NEW_CHAT')"
            data-testid="ai-team-new-chat"
            @click="openThread(null)"
          />
          <h3 class="m-0 text-xs font-medium uppercase text-n-slate-11">
            {{ t('CRM_AI_TEAM.CHATS') }}
          </h3>
          <p v-if="listError" class="m-0 text-sm text-n-ruby-11">
            {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
          </p>
          <p v-else-if="!threads.length" class="m-0 text-sm text-n-slate-11">
            {{ t('CRM_AI_TEAM.NO_CHATS') }}
          </p>
          <ul
            v-else
            class="flex flex-col gap-1 p-0 m-0 overflow-y-auto list-none max-h-48 lg:max-h-[50vh]"
          >
            <li v-for="thread in threads" :key="thread.id" class="min-w-0">
              <button
                type="button"
                class="w-full px-2 py-1.5 text-sm text-start break-words rounded-md"
                :class="
                  thread.id === threadId
                    ? 'bg-n-alpha-2 text-n-slate-12'
                    : 'text-n-slate-11 hover:bg-n-alpha-1'
                "
                :aria-current="thread.id === threadId ? 'true' : undefined"
                :title="threadTitle(thread)"
                data-testid="ai-team-thread"
                @click="openThread(thread.id)"
              >
                {{ threadTitle(thread) }}
              </button>
            </li>
          </ul>
        </section>
        <section class="flex flex-col min-w-0 gap-2">
          <h3 class="m-0 text-xs font-medium uppercase text-n-slate-11">
            {{ t('CRM_AI_TEAM.SCHEDULES.TITLE') }}
          </h3>
          <p v-if="!schedules.length" class="m-0 text-sm text-n-slate-11">
            {{ t('CRM_AI_TEAM.SCHEDULES.EMPTY') }}
          </p>
          <ul v-else class="flex flex-col gap-2 p-0 m-0 list-none">
            <li
              v-for="schedule in schedules"
              :key="schedule.id"
              class="flex items-start min-w-0 gap-2 p-2 rounded-lg outline outline-1 outline-n-weak"
              data-testid="ai-team-schedule"
            >
              <Switch
                :model-value="schedule.enabled"
                class="mt-0.5"
                :aria-label="
                  t('CRM_AI_TEAM.SCHEDULES.SWITCH', { prompt: schedule.prompt })
                "
                @update:model-value="toggleSchedule(schedule)"
              />
              <div class="flex flex-col flex-1 min-w-0">
                <span class="text-sm break-words text-n-slate-12">
                  {{ schedule.prompt }}
                </span>
                <span class="text-xs text-n-slate-11">
                  {{ t('CRM_AI_TEAM.SCHEDULES.AT', { hour: schedule.hour }) }}
                </span>
              </div>
              <Button
                icon="i-lucide-trash-2"
                size="xs"
                variant="ghost"
                color="slate"
                :aria-label="t('CRM_AI_TEAM.SCHEDULES.REMOVE')"
                :title="t('CRM_AI_TEAM.SCHEDULES.REMOVE')"
                @click="removeSchedule(schedule)"
              />
            </li>
          </ul>
        </section>
      </aside>
      <section
        class="flex flex-col min-w-0 h-[70vh] min-h-[26rem] rounded-xl outline outline-1 outline-n-weak bg-n-solid-1 overflow-hidden"
      >
        <AiTeamChat
          :thread-id="threadId"
          @thread="onThread"
          @scheduled="onScheduled"
        />
      </section>
    </div>
  </CrmPageLayout>
</template>
