<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import FieldError from './FieldError.vue';
import {
  BUTTON_LIMITS,
  canAddButton,
  canAddCallPermission,
  canAddUrlVariable,
  emptyButton,
  LIMITS,
  variableNames,
} from '../templateForm';

const props = defineProps({
  // Field name (as in validateForm) => message.
  errors: { type: Object, default: () => ({}) },
});

const form = defineModel('form', { type: Object, required: true });
const { t } = useI18n();

const ICONS = {
  QUICK_REPLY: 'i-lucide-reply',
  URL: 'i-lucide-external-link',
  PHONE_NUMBER: 'i-lucide-phone',
  COPY_CODE: 'i-lucide-copy',
};
const label = key => t(`WHATSAPP_TEMPLATE_MGMT.FORM.${key}`);
const errorOf = (index, field) => props.errors[`buttons.${index}.${field}`];
const messageType = (index, field) =>
  errorOf(index, field) ? 'error' : 'info';

const setButtons = buttons => {
  form.value = { ...form.value, buttons };
};
const addButton = type =>
  setButtons([...form.value.buttons, emptyButton(type)]);
const removeButton = index =>
  setButtons(form.value.buttons.filter((_, position) => position !== index));
const updateButton = (index, changes) =>
  setButtons(
    form.value.buttons.map((button, position) =>
      position === index ? { ...button, ...changes } : button
    )
  );
const setCallPermission = value => {
  form.value = { ...form.value, call_permission: value };
};

const showAloneHint = computed(
  () => !form.value.call_permission && form.value.buttons.length > 0
);
</script>

<template>
  <div class="flex flex-col gap-3">
    <div
      v-if="form.call_permission"
      class="flex items-start gap-3 p-3 border rounded-xl border-n-weak"
      data-test-id="template-call-permission"
    >
      <Icon
        icon="i-lucide-phone"
        class="mt-0.5 shrink-0 size-4 text-n-slate-11"
      />
      <div class="flex-1 min-w-0">
        <p class="mb-0 text-sm font-medium break-words text-n-slate-12">
          {{ label('BUTTON_TYPES.CALL_PERMISSION') }}
        </p>
        <p class="mt-1 mb-0 text-sm break-words text-n-slate-11">
          {{ label('CALL_PERMISSION_TEXT') }}
        </p>
        <FieldError :message="errors.call_permission" />
      </div>
      <Button
        icon="i-lucide-trash-2"
        ghost
        slate
        sm
        type="button"
        class="shrink-0"
        :aria-label="label('REMOVE_BUTTON')"
        data-test-id="template-call-permission-remove"
        @click="setCallPermission(false)"
      />
    </div>

    <div
      v-for="(button, index) in form.buttons"
      :key="index"
      class="flex flex-col gap-3 p-3 border rounded-xl border-n-weak"
      data-test-id="template-button"
    >
      <div class="flex items-center gap-2">
        <Icon
          :icon="ICONS[button.type]"
          class="shrink-0 size-4 text-n-slate-11"
        />
        <span class="flex-1 min-w-0 text-sm font-medium text-n-slate-12">
          {{ label(`BUTTON_TYPES.${button.type}`) }}
        </span>
        <Button
          icon="i-lucide-trash-2"
          ghost
          slate
          sm
          type="button"
          class="shrink-0"
          :aria-label="label('REMOVE_BUTTON')"
          data-test-id="template-button-remove"
          @click="removeButton(index)"
        />
      </div>
      <Input
        v-if="button.type !== 'COPY_CODE'"
        :model-value="button.text"
        :label="label('BUTTON_TEXT')"
        :maxlength="LIMITS.buttonText"
        :message="errorOf(index, 'text')"
        :message-type="messageType(index, 'text')"
        @update:model-value="updateButton(index, { text: $event })"
      />
      <template v-if="button.type === 'URL'">
        <Input
          :model-value="button.url"
          :label="label('BUTTON_URL')"
          type="url"
          placeholder="https://"
          :message="errorOf(index, 'url') || label('BUTTON_URL_HELP')"
          :message-type="messageType(index, 'url')"
          @update:model-value="updateButton(index, { url: $event })"
        />
        <Button
          v-if="canAddUrlVariable(button.url)"
          link
          sm
          type="button"
          class="self-start"
          icon="i-lucide-plus"
          :label="label('ADD_VARIABLE')"
          @click="updateButton(index, { url: `${button.url.trim()}{{1}}` })"
        />
        <Input
          v-if="variableNames(button.url).length"
          :model-value="button.example"
          :label="label('BUTTON_URL_EXAMPLE')"
          :maxlength="LIMITS.sample"
          :message="errorOf(index, 'example')"
          :message-type="messageType(index, 'example')"
          @update:model-value="updateButton(index, { example: $event })"
        />
      </template>
      <Input
        v-if="button.type === 'PHONE_NUMBER'"
        :model-value="button.phone_number"
        :label="label('BUTTON_PHONE')"
        type="tel"
        placeholder="+5511999999999"
        :message="errorOf(index, 'phone_number')"
        :message-type="messageType(index, 'phone_number')"
        @update:model-value="updateButton(index, { phone_number: $event })"
      />
      <Input
        v-if="button.type === 'COPY_CODE'"
        :model-value="button.example"
        :label="label('BUTTON_CODE')"
        :maxlength="LIMITS.copyCode"
        placeholder="PROMO10"
        :message="errorOf(index, 'example')"
        :message-type="messageType(index, 'example')"
        @update:model-value="updateButton(index, { example: $event })"
      />
    </div>
    <FieldError :message="errors.buttons" />

    <div v-if="!form.call_permission" class="flex flex-wrap gap-2">
      <Button
        v-for="(_, type) in BUTTON_LIMITS"
        :key="type"
        :icon="ICONS[type]"
        :label="label(`BUTTON_TYPES.${type}`)"
        slate
        faded
        sm
        type="button"
        :disabled="!canAddButton(form, type)"
        :data-test-id="`template-add-${type}`"
        @click="addButton(type)"
      />
      <Button
        icon="i-lucide-phone-call"
        :label="label('BUTTON_TYPES.CALL_PERMISSION')"
        slate
        faded
        sm
        type="button"
        :disabled="!canAddCallPermission(form)"
        data-test-id="template-add-call-permission"
        @click="setCallPermission(true)"
      />
    </div>
    <p v-if="showAloneHint" class="mb-0 text-sm text-n-slate-11">
      {{ label('CALL_PERMISSION_ALONE') }}
    </p>
  </div>
</template>
