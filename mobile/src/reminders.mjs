export function upcomingReminders(jobs, now = Date.now(), platform = '') {
  const result = [];
  for (const job of jobs) {
    if (job.status !== 'scheduled' || job.calendar_sync_status !== 'synced') continue;
    const at = Date.parse(job.scheduled_for);
    for (const hours of [24, 1]) {
      const due = at - hours * 3600000;
      if (!Number.isFinite(due) || due <= now) continue;
      const notification = {
        title: 'Property Care 360 appointment',
        body: hours === 24 ? 'Your appointment is tomorrow. Open the app for details.'
          : 'Your appointment is in one hour. Open the app for details.',
        schedule: { at: new Date(due) },
        extra: { jobId: job.id }
      };
      // Android may deliver ordinary notifications later than their requested time.
      if (platform === 'android') {
        notification.isExactNotification = false;
        notification.body = 'Open the app to check your upcoming appointment time.';
      }
      result.push(notification);
    }
  }
  return result.sort((a, b) => a.schedule.at - b.schedule.at).slice(0, 60)
    .map((item, i) => ({ ...item, id: i + 1 }));
}
