export function showPreview(event: MouseEvent) {
  if (!isPreviewButton(event)) {
    return false;
  }

  cancelDefaultEvent(event);
  window.nativeModules.core.notifyPreviewClicked();
  return true;
}

export function cancelDefaultEvent(event: MouseEvent) {
  if (isPreviewButton(event)) {
    event.preventDefault();
    event.stopPropagation();
  }
}

function isPreviewButton(event: MouseEvent) {
  return event.target instanceof HTMLElement && event.target.classList.contains('cm-md-previewButton');
}
