{{flutter_js}}
{{flutter_build_config}}

// Boot splash lives in index.html so it paints before any JS is downloaded.
// It is removed only after the Flutter entrypoint has actually run.
(function () {
  function hideBootSplash() {
    var splash = document.getElementById('uniqalbi-boot-splash');
    if (splash) {
      splash.classList.add('is-hidden');
      splash.remove();
    }
  }

  function reportBootError(error) {
    var status = document.getElementById('uniqalbi-boot-status');
    if (status) {
      status.textContent = 'UniQalbi could not start. Please reload the page.';
      status.style.color = '#B3261E';
    }
    console.error('UniQalbi web boot failed:', error);
  }

  _flutter.loader.load({
    serviceWorkerSettings: {
      serviceWorkerVersion: {{flutter_service_worker_version}}
    },
    onEntrypointLoaded: async function (engineInitializer) {
      try {
        var appRunner = await engineInitializer.initializeEngine();
        await appRunner.runApp();
        hideBootSplash();
      } catch (error) {
        reportBootError(error);
      }
    }
  });
})();
