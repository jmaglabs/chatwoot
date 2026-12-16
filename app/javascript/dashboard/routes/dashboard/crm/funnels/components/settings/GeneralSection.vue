<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';

// Name and description of the funnel ("Informações básicas").
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();

const NAME_MAX = 120;
const DESCRIPTION_MAX = 1000;

const name = ref('');
const description = ref('');
const submitted = ref(false);
const isSaving = ref(false);
const saveError = ref('');

const reset = () => {
  name.value = props.funnel.name || '';
  description.value = props.funnel.description || '';
  submitted.value = false;
  saveError.value = '';
};

watch(() => props.funnel.id, reset, { immediate: true });

const nameError = computed(() =>
  submitted.value && !name.value.trim()
    ? t('CRM_FUNNELS.SETTINGS.GENERAL.NAME_REQUIRED')
    : ''
);

const onSubmit = async () => {
  submitted.value = true;
  if (nameError.value) return;
  isSaving.value = true;
  saveError.value = '';
  try {
    const { data } = await CrmFunnelsAPI.update(props.funnel.id, {
      name: name.value.trim(),
      description: description.value.trim(),
    });
    emit('updated', data);
    useAlert(t('CRM_FUNNELS.SETTINGS.GENERAL.SAVED'));
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <form class="flex flex-col gap-5" novalidate @submit.prevent="onSubmit">
    <Input
      id="crm-funnel-settings-name"
      v-model="name"
      :label="t('CRM_FUNNELS.SETTINGS.GENERAL.NAME_LABEL')"
      :message="nameError"
      :message-type="nameError ? 'error' : 'info'"
      :maxlength="NAME_MAX"
      :disabled="isSaving"
    />
    <TextArea
      id="crm-funnel-settings-description"
      v-model="description"
      :label="t('CRM_FUNNELS.SETTINGS.GENERAL.DESCRIPTION_LABEL')"
      :max-length="DESCRIPTION_MAX"
      :disabled="isSaving"
      auto-height
    />
    <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11 mb-0">
      {{ saveError }}
    </p>
    <div>
      <Button
        type="submit"
        :label="t('CRM_FUNNELS.SETTINGS.GENERAL.SAVE')"
        :is-loading="isSaving"
        :disabled="isSaving"
      />
    </div>
  </form>
</template>
