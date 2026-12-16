<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import CardLayout from 'dashboard/components-next/CardLayout.vue';
import CrmPageLayout from './components/CrmPageLayout.vue';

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
const pageTitle = computed(() => {
  if (item.value) return item.value.title;
  return caseId.value ? '' : t('CRM_CASES.NEW');
});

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
  <CrmPageLayout
    :title="pageTitle"
    :description="!caseId ? t('CRM_CASES.NEW_DESCRIPTION') : ''"
    :back-url="accountScopedRoute('crm_cases', {}, { conversation })"
    :back-label="t('CRM_CASES.BACK')"
  >
    <template v-if="item" #meta>
      <RouterLink
        :to="
          accountScopedRoute('inbox_conversation', {
            conversation_id: item.conversation_id,
          })
        "
        class="self-start text-sm text-n-blue-11 hover:underline"
      >
        {{ t('CRM_CASES.CONVERSATION', { id: item.conversation_id }) }}
      </RouterLink>
    </template>
    <Spinner v-if="loading" class="self-center" />
    <p v-if="error" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t(error) }}
    </p>
    <CardLayout v-if="!caseId && conversation">
      <form class="flex flex-col gap-4" @submit.prevent="save">
        <Input
          v-model="title"
          :label="t('CRM_CASES.SUBJECT')"
          required
          maxlength="160"
        />
        <TextArea
          v-model="details"
          :label="t('CRM_CASES.DETAILS')"
          :max-length="4000"
          show-character-count
          auto-height
          min-height="8rem"
        />
        <Button
          type="submit"
          class="self-start"
          :disabled="saving || !title.trim() || !details.trim()"
          :is-loading="saving"
          :label="t('CRM_CASES.SAVE')"
        />
      </form>
    </CardLayout>
    <template v-if="item">
      <CardLayout>
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_CASES.DETAILS') }}
        </h2>
        <p
          class="mb-0 whitespace-pre-wrap break-words text-body-main text-n-slate-12"
        >
          {{ item.details }}
        </p>
      </CardLayout>
      <CardLayout>
        <template v-if="item.resolved_at">
          <h2 class="mb-0 text-heading-3 text-n-slate-12">
            {{
              t(
                item.pilot_origin
                  ? 'CRM_CASES.PILOT_RESPONSE'
                  : 'CRM_CASES.RESOLUTION'
              )
            }}
          </h2>
          <p
            class="mb-0 whitespace-pre-wrap break-words text-body-main text-n-slate-12"
          >
            {{ item.resolution }}
          </p>
        </template>
        <form v-else class="flex flex-col gap-4" @submit.prevent="save">
          <TextArea
            v-model="resolution"
            :label="t('CRM_CASES.RESOLUTION')"
            :max-length="4000"
            show-character-count
            auto-height
            min-height="6rem"
          />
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
      </CardLayout>
    </template>
  </CrmPageLayout>
</template>
