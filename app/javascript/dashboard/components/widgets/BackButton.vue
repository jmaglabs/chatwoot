<script setup>
import router from '../../routes/index';
const props = defineProps({
  backUrl: {
    type: [String, Object],
    default: '',
  },
  buttonLabel: {
    type: String,
    default: '',
  },
  compact: {
    type: Boolean,
    default: false,
  },
  // Only the arrow, for the one line header of a phone. The label stays as the
  // accessible name of the button.
  iconOnly: {
    type: Boolean,
    default: false,
  },
});

const goBack = () => {
  if (props.backUrl !== '') {
    router.push(props.backUrl);
  } else {
    router.go(-1);
  }
};

const buttonStyleClass = props.compact ? 'text-sm' : 'text-base';
</script>

<template>
  <button
    v-if="iconOnly"
    type="button"
    class="flex items-center justify-center shrink-0 p-0 -ms-1 size-8 rounded-lg cursor-pointer text-n-slate-11 hover:bg-n-alpha-2"
    :aria-label="buttonLabel || $t('GENERAL_SETTINGS.BACK')"
    data-testid="back-button-icon"
    @click.capture="goBack"
  >
    <i
      class="i-lucide-chevron-left text-xl rtl:rotate-180"
      aria-hidden="true"
    />
  </button>
  <button
    v-else
    class="flex items-center p-0 font-normal cursor-pointer text-n-slate-11"
    :class="buttonStyleClass"
    @click.capture="goBack"
  >
    <i class="i-lucide-chevron-left -ml-1 text-lg" />
    {{ buttonLabel || $t('GENERAL_SETTINGS.BACK') }}
  </button>
</template>
