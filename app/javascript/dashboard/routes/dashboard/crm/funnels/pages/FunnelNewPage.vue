<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { ROUTES, TEMPLATE_ICONS, TEMPLATES } from '../helpers/constants';
import { setLastFunnelId } from '../helpers/funnels';

// Creates a funnel from a template. No template comes chosen.
const { t } = useI18n();
const router = useRouter();
const { accountId, accountScopedRoute } = useAccount();

const NAME_MAX = 120;
const DESCRIPTION_MAX = 1000;

const template = ref('');
const name = ref('');
const description = ref('');
const submitted = ref(false);
const isSaving = ref(false);
const saveError = ref('');

const templateTexts = () => ({
  blank: {
    name: t('CRM_FUNNELS.NEW.TEMPLATES.BLANK.NAME'),
    preview: t('CRM_FUNNELS.NEW.TEMPLATES.BLANK.PREVIEW'),
  },
  sales: {
    name: t('CRM_FUNNELS.NEW.TEMPLATES.SALES.NAME'),
    preview: t('CRM_FUNNELS.NEW.TEMPLATES.SALES.PREVIEW'),
  },
  support: {
    name: t('CRM_FUNNELS.NEW.TEMPLATES.SUPPORT.NAME'),
    preview: t('CRM_FUNNELS.NEW.TEMPLATES.SUPPORT.PREVIEW'),
  },
  recruitment: {
    name: t('CRM_FUNNELS.NEW.TEMPLATES.RECRUITMENT.NAME'),
    preview: t('CRM_FUNNELS.NEW.TEMPLATES.RECRUITMENT.PREVIEW'),
  },
});

const templates = computed(() => {
  const texts = templateTexts();
  return TEMPLATES.map(key => ({
    key,
    icon: TEMPLATE_ICONS[key],
    ...texts[key],
  }));
});

const templateError = computed(() =>
  submitted.value && !template.value
    ? t('CRM_FUNNELS.NEW.TEMPLATE_REQUIRED')
    : ''
);

const nameError = computed(() =>
  submitted.value && !name.value.trim()
    ? t('CRM_FUNNELS.NEW.NAME_REQUIRED')
    : ''
);

const onSubmit = async () => {
  submitted.value = true;
  if (templateError.value || nameError.value) return;
  isSaving.value = true;
  saveError.value = '';
  try {
    const { data } = await CrmFunnelsAPI.create({
      name: name.value.trim(),
      description: description.value.trim(),
      template: template.value,
    });
    setLastFunnelId(accountId.value, data.id);
    useAlert(t('CRM_FUNNELS.NEW.CREATED'));
    router.push(accountScopedRoute(ROUTES.BOARD, { funnelId: data.id }));
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_FUNNELS.NEW.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto">
    <div class="flex flex-col w-full max-w-3xl gap-6 px-6 py-5 mx-auto">
      <div>
        <Button
          :label="t('CRM_FUNNELS.MANAGE.TITLE')"
          icon="i-lucide-arrow-left"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          @click="router.push(accountScopedRoute(ROUTES.MANAGE))"
        />
      </div>
      <h1 class="text-xl font-medium text-n-slate-12 mb-0">
        {{ t('CRM_FUNNELS.NEW.TITLE') }}
      </h1>

      <form class="flex flex-col gap-6" novalidate @submit.prevent="onSubmit">
        <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
          <legend class="mb-1 text-sm font-medium text-n-slate-12">
            {{ t('CRM_FUNNELS.NEW.TEMPLATE_LABEL') }}
          </legend>
          <div class="grid gap-3 sm:grid-cols-2">
            <label
              v-for="item in templates"
              :key="item.key"
              class="relative flex items-start gap-3 p-3 border rounded-xl cursor-pointer has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
              :class="
                template === item.key
                  ? 'border-n-brand bg-n-alpha-1'
                  : 'border-n-weak hover:bg-n-alpha-1'
              "
            >
              <input
                v-model="template"
                type="radio"
                name="crm-funnel-template"
                class="sr-only"
                :value="item.key"
                :disabled="isSaving"
              />
              <span
                class="flex items-center justify-center flex-shrink-0 rounded-lg size-8 bg-n-alpha-2"
              >
                <Icon :icon="item.icon" class="size-4 text-n-slate-12" />
              </span>
              <span class="flex flex-col min-w-0 gap-1">
                <span class="text-sm font-medium text-n-slate-12">
                  {{ item.name }}
                </span>
                <span class="text-xs text-n-slate-11">{{ item.preview }}</span>
              </span>
              <Icon
                v-if="template === item.key"
                icon="i-lucide-circle-check"
                class="flex-shrink-0 size-4 ms-auto text-n-brand"
              />
            </label>
          </div>
          <p class="text-xs text-n-slate-11 mb-0">
            {{ t('CRM_FUNNELS.NEW.TEMPLATE_HINT') }}
          </p>
          <p v-if="templateError" class="text-sm text-n-ruby-9 mb-0">
            {{ templateError }}
          </p>
        </fieldset>

        <Input
          id="crm-funnel-name"
          v-model="name"
          :label="t('CRM_FUNNELS.NEW.NAME_LABEL')"
          :placeholder="t('CRM_FUNNELS.NEW.NAME_PLACEHOLDER')"
          :message="nameError"
          :message-type="nameError ? 'error' : 'info'"
          :maxlength="NAME_MAX"
          :disabled="isSaving"
        />

        <TextArea
          id="crm-funnel-description"
          v-model="description"
          :label="t('CRM_FUNNELS.NEW.DESCRIPTION_LABEL')"
          :placeholder="t('CRM_FUNNELS.NEW.DESCRIPTION_PLACEHOLDER')"
          :max-length="DESCRIPTION_MAX"
          :disabled="isSaving"
          auto-height
        />

        <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ saveError }}
        </p>

        <div class="flex items-center gap-2">
          <Button
            type="submit"
            :label="t('CRM_FUNNELS.NEW.SUBMIT')"
            :is-loading="isSaving"
            :disabled="isSaving"
          />
          <Button
            type="button"
            color="slate"
            variant="faded"
            :label="t('CRM_FUNNELS.CANCEL')"
            :disabled="isSaving"
            @click="router.push(accountScopedRoute(ROUTES.MANAGE))"
          />
        </div>
      </form>
    </div>
  </main>
</template>
