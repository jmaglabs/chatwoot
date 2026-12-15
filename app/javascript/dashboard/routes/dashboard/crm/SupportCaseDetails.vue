<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const { t } = useI18n();
const router = useRouter();
const { accountId, route, accountScopedRoute } = useAccount();
const item = ref(null);
const title = ref('');
const details = ref('');
const resolution = ref('');
const loading = ref(false);
const saving = ref(false);
const error = ref('');
const caseId = computed(() => route.params.caseId);
const conversation = computed(() => route.query.conversation);

watch(
  [accountId, caseId],
  async ([, id], _, onCleanup) => {
    let active = true;
    onCleanup(() => {
      active = false;
    });
    item.value = null;
    resolution.value = '';
    error.value = '';
    loading.value = !!id;
    if (!id) return;
    try {
      const { data } = await SupportCasesAPI.show(id);
      if (active) item.value = data;
    } catch {
      if (active) error.value = 'CRM_CASES.LOAD';
    } finally {
      if (active) loading.value = false;
    }
  },
  { immediate: true }
);

async function save() {
  if (saving.value) return;
  const location = route.fullPath;
  saving.value = true;
  error.value = '';
  try {
    const { data } = caseId.value
      ? await SupportCasesAPI.resolve(caseId.value, resolution.value.trim())
      : await SupportCasesAPI.create({
          support_case: {
            conversation_id: conversation.value,
            title: title.value.trim(),
            details: details.value.trim(),
          },
        });
    if (route.fullPath !== location) return;
    if (caseId.value) {
      item.value = data;
    } else {
      await router.replace(
        accountScopedRoute(
          'crm_case',
          { caseId: data.id },
          { conversation: conversation.value }
        )
      );
    }
  } catch {
    if (route.fullPath === location) {
      error.value = caseId.value
        ? 'CRM_CASES.RESOLVE_ERROR'
        : 'CRM_CASES.SAVE_ERROR';
    }
  } finally {
    saving.value = false;
  }
}
</script>

<template>
  <main
    class="flex min-w-0 flex-1 flex-col gap-4 overflow-auto bg-n-background p-5"
  >
    <RouterLink
      :to="accountScopedRoute('crm_cases', {}, { conversation })"
      class="self-start text-sm text-n-blue-11"
    >
      {{ t('CRM_CASES.BACK') }}
    </RouterLink>
    <Spinner v-if="loading" class="self-center" />
    <p v-if="error" role="alert" class="m-0 text-sm text-n-ruby-11">
      {{ t(error) }}
    </p>
    <form
      v-if="!caseId && conversation"
      class="flex max-w-xl flex-col gap-3"
      @submit.prevent="save"
    >
      <h1 class="m-0 text-lg font-semibold">{{ t('CRM_CASES.NEW') }}</h1>
      <label>
        {{ t('CRM_CASES.SUBJECT') }}
        <input v-model="title" required maxlength="160" type="text" />
      </label>
      <label>
        {{ t('CRM_CASES.DETAILS') }}
        <textarea v-model="details" required maxlength="4000" rows="5" />
      </label>
      <Button
        type="submit"
        class="self-start"
        :disabled="saving || !title.trim() || !details.trim()"
        :is-loading="saving"
        :label="t('CRM_CASES.SAVE')"
      />
    </form>
    <section v-if="item" class="flex max-w-xl flex-col gap-4">
      <h1 class="m-0 break-words text-lg font-semibold">{{ item.title }}</h1>
      <RouterLink
        :to="
          accountScopedRoute('inbox_conversation', {
            conversation_id: item.conversation_id,
          })
        "
        class="self-start text-sm text-n-blue-11"
      >
        {{ t('CRM_CASES.CONVERSATION', { id: item.conversation_id }) }}
      </RouterLink>
      <p class="m-0 whitespace-pre-wrap break-words">{{ item.details }}</p>
      <template v-if="item.resolved_at">
        <h2 class="m-0 text-sm font-semibold">
          {{
            t(
              item.pilot_origin
                ? 'CRM_CASES.PILOT_RESPONSE'
                : 'CRM_CASES.RESOLUTION'
            )
          }}
        </h2>
        <p class="m-0 whitespace-pre-wrap break-words">{{ item.resolution }}</p>
      </template>
      <form v-else class="flex flex-col gap-3" @submit.prevent="save">
        <label>
          {{ t('CRM_CASES.RESOLUTION') }}
          <textarea v-model="resolution" required maxlength="4000" rows="4" />
        </label>
        <Button
          type="submit"
          class="self-start"
          :disabled="saving || !resolution.trim()"
          :is-loading="saving"
          :label="
            t(
              item.pilot_origin
                ? 'CRM_CASES.PILOT_RESOLVE'
                : 'CRM_CASES.RESOLVE'
            )
          "
        />
      </form>
    </section>
  </main>
</template>
