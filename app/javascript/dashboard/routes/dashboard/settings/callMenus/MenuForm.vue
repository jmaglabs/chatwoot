<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';

import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import TwilioVoiceMenusAPI from 'dashboard/api/twilioVoiceMenus';
import BackButton from 'dashboard/components/widgets/BackButton.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import FieldError from '../templates/components/FieldError.vue';
import MenuStepFields from './MenuStepFields.vue';
import MenuSimulator from './MenuSimulator.vue';
import {
  DIGITS,
  LIMITS,
  MAX_AUDIO_MB,
  audioProblem,
  buildPayload,
  emptyForm,
  emptyOption,
  formFromMenu,
  nextDigit,
  serverErrorCode,
  validateForm,
} from './menuForm';

// Own screen to create or edit a "Menu de atendimento", with the preview (simulator) beside it.
const route = useRoute();
const router = useRouter();
const store = useStore();
const { accountScopedRoute } = useAccount();
const { t } = useI18n();

const teams = useMapGetter('teams/getTeams');
const agents = useMapGetter('agents/getAgents');

const menuId = computed(() =>
  route.params.menuId ? Number(route.params.menuId) : null
);
const editing = computed(() => Boolean(menuId.value));
const listRoute = computed(() => accountScopedRoute('settings_call_menus'));

const form = reactive(emptyForm());
const otherMenus = ref([]);
const isLoading = ref(false);
const notFound = ref(false);
const isSaving = ref(false);
const showErrors = ref(false);
const serverCode = ref(null);
// Own recording of the greeting: picked here, uploaded after the menu is saved (it needs the menu id).
const audioInput = ref(null);
const audioFile = ref(null);
const removeAudio = ref(false);
const audioCode = ref(null);

const PARAMS = {
  NAME: { max: LIMITS.name },
  TIMEOUT: { min: LIMITS.minTimeout, max: LIMITS.maxTimeout },
  ATTEMPTS: { min: LIMITS.minAttempts, max: LIMITS.maxAttempts },
  AUDIO_SIZE: { max: MAX_AUDIO_MB },
};
const errorText = code =>
  code ? t(`CALL_MENUS.ERRORS.${code}`, PARAMS[code] || {}) : '';

const localErrors = computed(() => validateForm(form));
const errors = computed(() => {
  const shown = showErrors.value ? { ...localErrors.value } : {};
  if (serverCode.value === 'NAME_TAKEN') shown.name = 'NAME_TAKEN';
  return Object.fromEntries(
    Object.entries(shown).map(([field, code]) => [field, errorText(code)])
  );
});
const submitError = computed(() => {
  if (!serverCode.value || serverCode.value === 'NAME_TAKEN') return '';
  return serverCode.value === 'SAVE_ERROR'
    ? t('CALL_MENUS.FORM.SAVE_ERROR')
    : errorText(serverCode.value);
});

const teamOptions = computed(() =>
  (teams.value || []).map(team => ({ value: team.id, label: team.name }))
);
const agentOptions = computed(() =>
  (agents.value || []).map(agent => ({
    value: agent.id,
    label: agent.available_name || agent.name,
  }))
);
const menuOptions = computed(() =>
  otherMenus.value
    .filter(menu => menu.id !== menuId.value)
    .map(menu => ({ value: menu.id, label: menu.name }))
);
const targets = computed(() => ({
  team: teamOptions.value,
  agent: agentOptions.value,
  menu: menuOptions.value,
}));

const digitOptions = option =>
  DIGITS.map(digit => ({
    value: digit,
    label: digit,
    disabled: form.options.some(
      other => other.key !== option.key && other.digit === digit
    ),
  }));

const canAddOption = computed(() => form.options.length < DIGITS.length);
const addOption = () => {
  if (canAddOption.value)
    form.options.push(emptyOption(nextDigit(form.options)));
};
const removeOption = key => {
  form.options = form.options.filter(option => option.key !== key);
};

const currentAudio = computed(() =>
  removeAudio.value ? null : form.greeting_audio
);
const audioError = computed(() =>
  audioCode.value
    ? t(`CALL_MENUS.ERRORS.${audioCode.value}`, PARAMS[audioCode.value] || {})
    : ''
);
const pickAudio = event => {
  const [file] = event.target.files || [];
  event.target.value = '';
  if (!file) return;
  audioCode.value = audioProblem(file);
  if (audioCode.value) return;
  audioFile.value = file;
  removeAudio.value = false;
};
const dropAudio = () => {
  audioCode.value = null;
  if (audioFile.value) audioFile.value = null;
  else removeAudio.value = true;
};

// The menu as the server would play it: what the preview walks through, even before saving.
const draftMenu = computed(() => ({
  id: menuId.value,
  ...buildPayload(form),
  greeting_audio: audioFile.value
    ? { filename: audioFile.value.name }
    : currentAudio.value,
}));

// After the menu is saved: send the new recording or remove the old one. False when that failed.
const saveAudio = async id => {
  try {
    if (audioFile.value)
      await TwilioVoiceMenusAPI.attachGreetingAudio(id, audioFile.value);
    else if (removeAudio.value && form.greeting_audio)
      await TwilioVoiceMenusAPI.removeGreetingAudio(id);
    return true;
  } catch (error) {
    audioCode.value = serverErrorCode(error?.response?.data?.codes) || null;
    return false;
  }
};

const load = async () => {
  isLoading.value = true;
  try {
    const [{ data: list }] = await Promise.all([
      TwilioVoiceMenusAPI.get(),
      store.dispatch('teams/get'),
      store.dispatch('agents/get'),
    ]);
    otherMenus.value = list.payload || [];
    if (editing.value) {
      const menu = otherMenus.value.find(item => item.id === menuId.value);
      if (menu) Object.assign(form, formFromMenu(menu));
      else notFound.value = true;
    }
  } catch {
    notFound.value = editing.value;
  } finally {
    isLoading.value = false;
  }
};

const focusFirstError = () => {
  requestAnimationFrame(() => {
    document
      .querySelector(
        '[data-has-error="true"] input, [data-has-error="true"] select, [data-has-error="true"] textarea'
      )
      ?.focus();
  });
};

const submit = async () => {
  showErrors.value = true;
  serverCode.value = null;
  if (Object.keys(localErrors.value).length) {
    focusFirstError();
    return;
  }

  isSaving.value = true;
  try {
    const payload = buildPayload(form);
    const { data } = editing.value
      ? await TwilioVoiceMenusAPI.updateMenu(menuId.value, payload)
      : await TwilioVoiceMenusAPI.createMenu(payload);
    const id = data?.id ?? menuId.value;
    if (!(await saveAudio(id))) {
      // The menu is saved; keep the admin here (on the edit screen) to try the recording again.
      useAlert(t('CALL_MENUS.FORM.GREETING_AUDIO_ERROR'));
      if (!editing.value && id)
        router.replace({
          name: 'settings_call_menus_edit',
          params: { ...route.params, menuId: id },
        });
      return;
    }
    useAlert(
      t(editing.value ? 'CALL_MENUS.FORM.SAVED' : 'CALL_MENUS.FORM.CREATED')
    );
    router.push(listRoute.value);
  } catch (error) {
    serverCode.value =
      serverErrorCode(error?.response?.data?.codes) || 'SAVE_ERROR';
    focusFirstError();
  } finally {
    isSaving.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div class="flex flex-col w-full min-w-0 gap-5 pb-8 font-inter">
    <header class="flex flex-col items-start gap-1">
      <BackButton
        compact
        :back-url="listRoute"
        :button-label="t('CALL_MENUS.FORM.BACK')"
      />
      <h1 class="mt-1 text-heading-1 text-n-slate-12">
        {{
          editing
            ? t('CALL_MENUS.FORM.EDIT_TITLE')
            : t('CALL_MENUS.FORM.NEW_TITLE')
        }}
      </h1>
      <p class="max-w-3xl mb-0 text-body-main text-n-slate-11">
        {{ t('CALL_MENUS.FORM.DESCRIPTION') }}
      </p>
    </header>

    <woot-loading-state
      v-if="isLoading"
      :message="t('CALL_MENUS.FORM.LOADING')"
    />
    <p
      v-else-if="notFound"
      class="py-10 mb-0 text-base text-center break-words text-n-slate-12"
      data-test-id="call-menu-not-found"
    >
      {{ t('CALL_MENUS.FORM.NOT_FOUND') }}
    </p>

    <form
      v-else
      class="grid items-start min-w-0 gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]"
      novalidate
      data-test-id="call-menu-form"
      @submit.prevent="submit"
    >
      <div class="flex flex-col min-w-0 gap-6">
        <p
          class="p-3 mb-0 text-sm break-words rounded-xl bg-n-alpha-2 text-n-slate-12"
          data-test-id="call-menu-order-note"
        >
          {{ t('CALL_MENUS.FORM.ORDER_NOTE') }}
        </p>

        <div class="flex flex-col gap-1.5" :data-has-error="!!errors.name">
          <Input
            id="call-menu-name"
            v-model="form.name"
            :label="t('CALL_MENUS.FORM.NAME')"
            :placeholder="t('CALL_MENUS.FORM.NAME_PLACEHOLDER')"
            :maxlength="LIMITS.name"
            :message="errors.name"
            :message-type="errors.name ? 'error' : 'info'"
          />
        </div>

        <div class="flex flex-col gap-1.5" :data-has-error="!!errors.greeting">
          <TextArea
            id="call-menu-greeting"
            v-model="form.greeting"
            :label="t('CALL_MENUS.FORM.GREETING')"
            :placeholder="t('CALL_MENUS.FORM.GREETING_PLACEHOLDER')"
            :max-length="LIMITS.greeting"
            show-character-count
            auto-height
            :message="errors.greeting"
            :message-type="errors.greeting ? 'error' : 'info'"
          />
          <!-- Help below the field, not in TextArea's message line: that line is cut on phones. -->
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{ t('CALL_MENUS.FORM.GREETING_HELP') }}
          </p>
        </div>

        <div
          class="flex flex-col min-w-0 gap-1.5"
          data-test-id="call-menu-audio"
        >
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CALL_MENUS.FORM.GREETING_AUDIO') }}
          </span>
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{
              t('CALL_MENUS.FORM.GREETING_AUDIO_HELP', { max: MAX_AUDIO_MB })
            }}
          </p>
          <p
            v-if="audioFile || currentAudio"
            class="mb-0 text-sm break-words text-n-slate-12"
            data-test-id="call-menu-audio-name"
          >
            {{
              audioFile
                ? t('CALL_MENUS.FORM.GREETING_AUDIO_PENDING', {
                    name: audioFile.name,
                  })
                : t('CALL_MENUS.FORM.GREETING_AUDIO_CURRENT', {
                    name: currentAudio.filename,
                  })
            }}
          </p>
          <p
            v-else-if="removeAudio"
            class="mb-0 text-sm break-words text-n-amber-11"
            data-test-id="call-menu-audio-removing"
          >
            {{ t('CALL_MENUS.FORM.GREETING_AUDIO_REMOVING') }}
          </p>
          <audio
            v-if="!audioFile && currentAudio?.url"
            :src="currentAudio.url"
            controls
            preload="none"
            class="w-full max-w-sm"
          />
          <div class="flex flex-wrap items-center gap-2">
            <Button
              type="button"
              faded
              slate
              sm
              icon="i-lucide-file-audio"
              :label="t('CALL_MENUS.FORM.GREETING_AUDIO_PICK')"
              data-test-id="call-menu-audio-pick"
              @click="audioInput.click()"
            />
            <Button
              v-if="audioFile || currentAudio"
              type="button"
              faded
              ruby
              sm
              icon="i-lucide-trash-2"
              :label="t('CALL_MENUS.FORM.GREETING_AUDIO_REMOVE')"
              data-test-id="call-menu-audio-remove"
              @click="dropAudio"
            />
          </div>
          <input
            ref="audioInput"
            type="file"
            accept="audio/mpeg,audio/wav,.mp3,.wav"
            class="sr-only"
            data-test-id="call-menu-audio-input"
            @change="pickAudio"
          />
          <p
            v-if="audioError"
            class="mb-0 text-sm break-words text-n-ruby-11"
            role="alert"
            data-test-id="call-menu-audio-error"
          >
            {{ audioError }}
          </p>
        </div>

        <div class="grid gap-4 sm:grid-cols-2">
          <div :data-has-error="!!errors.timeout_seconds">
            <Input
              id="call-menu-timeout"
              v-model="form.timeout_seconds"
              type="number"
              :min="String(LIMITS.minTimeout)"
              :max="String(LIMITS.maxTimeout)"
              :label="t('CALL_MENUS.FORM.TIMEOUT')"
              :message="
                errors.timeout_seconds ||
                t('CALL_MENUS.FORM.TIMEOUT_HELP', PARAMS.TIMEOUT)
              "
              :message-type="errors.timeout_seconds ? 'error' : 'info'"
            />
          </div>
          <div :data-has-error="!!errors.max_attempts">
            <Input
              id="call-menu-attempts"
              v-model="form.max_attempts"
              type="number"
              :min="String(LIMITS.minAttempts)"
              :max="String(LIMITS.maxAttempts)"
              :label="t('CALL_MENUS.FORM.ATTEMPTS')"
              :message="
                errors.max_attempts ||
                t('CALL_MENUS.FORM.ATTEMPTS_HELP', PARAMS.ATTEMPTS)
              "
              :message-type="errors.max_attempts ? 'error' : 'info'"
            />
          </div>
        </div>

        <fieldset class="flex flex-col min-w-0 gap-3">
          <legend class="mb-1 text-heading-3 text-n-slate-12">
            {{ t('CALL_MENUS.FORM.OPTIONS') }}
          </legend>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CALL_MENUS.FORM.OPTIONS_HELP') }}
          </p>
          <FieldError :message="errors.options" />

          <div
            v-for="option in form.options"
            :key="option.key"
            class="flex flex-col min-w-0 gap-3 p-3 border rounded-xl border-n-weak"
            data-test-id="call-menu-option"
          >
            <div class="flex items-center justify-between gap-2">
              <span class="text-sm font-medium text-n-slate-12">
                {{
                  option.digit
                    ? t('CALL_MENUS.FORM.OPTION_TITLE', { digit: option.digit })
                    : t('CALL_MENUS.FORM.OPTION_NEW')
                }}
              </span>
              <Button
                type="button"
                icon="i-lucide-trash-2"
                color="slate"
                size="sm"
                variant="ghost"
                :aria-label="
                  t('CALL_MENUS.FORM.REMOVE_OPTION', {
                    digit: option.digit || '',
                  })
                "
                data-test-id="call-menu-option-remove"
                @click="removeOption(option.key)"
              />
            </div>
            <div class="grid min-w-0 gap-3 sm:grid-cols-[6rem_minmax(0,1fr)]">
              <div
                class="flex flex-col gap-1 min-w-0"
                :data-has-error="!!errors[`options.${option.key}.digit`]"
              >
                <label
                  :for="`${option.key}-digit`"
                  class="mb-0 text-sm font-medium text-n-slate-12"
                >
                  {{ t('CALL_MENUS.FORM.KEY') }}
                </label>
                <select
                  :id="`${option.key}-digit`"
                  v-model="option.digit"
                  class="w-full !mb-0 text-sm rounded-lg bg-n-surface-1 border-0 outline outline-1 -outline-offset-1"
                  :class="
                    errors[`options.${option.key}.digit`]
                      ? 'outline-n-ruby-8'
                      : 'outline-n-weak'
                  "
                  data-test-id="call-menu-option-digit"
                >
                  <option value="" disabled>
                    {{ t('CALL_MENUS.FORM.KEY_PLACEHOLDER') }}
                  </option>
                  <option
                    v-for="item in digitOptions(option)"
                    :key="item.value"
                    :value="item.value"
                    :disabled="item.disabled"
                  >
                    {{ item.label }}
                  </option>
                </select>
                <FieldError :message="errors[`options.${option.key}.digit`]" />
              </div>
              <div
                class="min-w-0"
                :data-has-error="!!errors[`options.${option.key}.label`]"
              >
                <Input
                  :id="`${option.key}-label`"
                  v-model="option.label"
                  :label="t('CALL_MENUS.FORM.LABEL')"
                  :placeholder="t('CALL_MENUS.FORM.LABEL_PLACEHOLDER')"
                  :maxlength="LIMITS.label"
                  :message="errors[`options.${option.key}.label`]"
                  :message-type="
                    errors[`options.${option.key}.label`] ? 'error' : 'info'
                  "
                />
              </div>
            </div>
            <MenuStepFields
              :step="option"
              :id-prefix="option.key"
              :error-prefix="`options.${option.key}`"
              :errors="errors"
              :targets="targets"
              allow-repeat
              @change="patch => Object.assign(option, patch)"
            />
          </div>

          <Button
            type="button"
            icon="i-lucide-plus"
            color="slate"
            size="sm"
            variant="faded"
            class="self-start"
            :label="t('CALL_MENUS.FORM.ADD_OPTION')"
            :disabled="!canAddOption"
            data-test-id="call-menu-add-option"
            @click="addOption"
          />
        </fieldset>

        <fieldset class="flex flex-col min-w-0 gap-3">
          <legend class="mb-1 text-heading-3 text-n-slate-12">
            {{ t('CALL_MENUS.FORM.FALLBACK') }}
          </legend>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CALL_MENUS.FORM.FALLBACK_HELP') }}
          </p>
          <div
            class="flex flex-col min-w-0 gap-3 p-3 border rounded-xl border-n-weak"
          >
            <MenuStepFields
              :step="form.fallback"
              id-prefix="fallback"
              error-prefix="fallback"
              :errors="errors"
              :targets="targets"
              @change="patch => Object.assign(form.fallback, patch)"
            />
          </div>
        </fieldset>

        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CALL_MENUS.FORM.RINGS_ONLY_ACCESS') }}
        </p>

        <p
          v-if="submitError"
          class="p-3 mb-0 text-sm break-words rounded-xl bg-n-ruby-3 text-n-ruby-11"
          role="alert"
          data-test-id="call-menu-submit-error"
        >
          {{ submitError }}
        </p>
        <p
          v-else-if="showErrors && Object.keys(localErrors).length"
          class="mb-0 text-sm text-n-ruby-11"
          role="alert"
        >
          {{ t('CALL_MENUS.FORM.FIX_ERRORS') }}
        </p>

        <div class="flex flex-col-reverse gap-3 sm:flex-row">
          <Button
            type="button"
            color="slate"
            variant="faded"
            class="w-full sm:w-auto"
            :label="t('CALL_MENUS.FORM.CANCEL')"
            @click="router.push(listRoute)"
          />
          <Button
            type="submit"
            class="w-full sm:w-auto"
            :label="
              editing ? t('CALL_MENUS.FORM.SAVE') : t('CALL_MENUS.FORM.CREATE')
            "
            :is-loading="isSaving"
            :disabled="isSaving"
            data-test-id="call-menu-submit"
          />
        </div>
      </div>

      <aside class="min-w-0 lg:sticky lg:top-4">
        <MenuSimulator
          :menu="draftMenu"
          :menus="otherMenus"
          :teams="teams || []"
          :agents="agents || []"
        />
      </aside>
    </form>
  </div>
</template>
