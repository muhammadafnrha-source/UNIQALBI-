// Firestore security rules tests. Run with the local emulator:
//   firebase emulators:exec --only firestore --project uniqalbi-dev --config firebase/firebase.json "npm --prefix firebase/tests test"
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";

const here = dirname(fileURLToPath(import.meta.url));
const rules = readFileSync(join(here, "..", "firestore.rules"), "utf8");

const testEnv = await initializeTestEnvironment({
  projectId: "uniqalbi-rules-test",
  firestore: { rules, host: "127.0.0.1", port: 8080 },
});

const seed = (uid, data) =>
  testEnv.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`users/${uid}`).set(data);
  });

async function run() {
  await seed("student-a", {
    role: "student",
    universityId: "uni-a",
    status: "active",
  });
  await seed("student-b", {
    role: "student",
    universityId: "uni-b",
    status: "active",
  });
  await seed("student-c", {
    role: "student",
    universityId: "uni-a",
    status: "active",
  });
  await seed("student-d", {
    role: "student",
    universityId: "uni-b",
    status: "active",
  });
  await seed("escalate-me", {
    role: "student",
    universityId: "uni-a",
    status: "active",
  });
  await seed("super", { role: "super_admin", universityId: null });
  await seed("platform", { role: "platform_admin", universityId: null });
  await seed("uni-admin-a", { role: "university_admin", universityId: "uni-a" });
  await seed("uni-admin-b", { role: "university_admin", universityId: "uni-b" });
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc("deletion_jobs/job-1").set({ status: "pending" });
    await ctx.firestore().doc("audit_logs/log-1").set({ action: "seed" });
    await ctx.firestore().doc("service_categories/food").set({ key: "food", status: "active" });
    await ctx.firestore().doc("food_categories/breakfast").set({ key: "breakfast", status: "active" });
    await ctx.firestore().doc("banners/banner-active").set({ status: "active" });
    await ctx.firestore().doc("banners/banner-inactive").set({ status: "inactive" });
    await ctx.firestore().doc("announcements/ann-published").set({ status: "published" });
    await ctx.firestore().doc("announcements/ann-draft").set({ status: "draft" });
    await ctx.firestore().doc("service_listings/listing-approved").set({
      approvalStatus: "approved", available: true, universityId: "uni-a", providerId: "provider-a",
    });
    await ctx.firestore().doc("service_listings/listing-pending").set({
      approvalStatus: "pending", available: true, universityId: "uni-a", providerId: "provider-a",
    });
    await ctx.firestore().doc("provider_profiles/student-a").set({ uid: "student-a", status: "active", approved: true, universityId: "uni-a" });
    await ctx.firestore().doc("notifications/n1").set({ userId: "student-a", title: "Hi", read: false, createdAt: new Date() });
    await ctx.firestore().doc("notifications/n2").set({ userId: "student-b", title: "Other", read: false, createdAt: new Date() });
    await ctx.firestore().doc("notifications/broadcast-legacy").set({ type: "broadcast", title: "Legacy broadcast", read: false, createdAt: new Date() });
    await ctx.firestore().doc("notification_preferences/student-a").set({ messages: true, orders: true, community: true, system: true });
    await ctx.firestore().doc("uniqsnap/snap-1").set({
      id: "snap-1",
      senderId: "student-a",
      senderDisplayName: "Student A",
      universityId: "uni-a",
      audience: "university",
      mediaType: "photo",
      status: "active",
      r2Key: "uniqsnap/student-a/snap-1.jpg",
      createdAt: new Date(),
      expiresAt: new Date(Date.now() + 24 * 60 * 60 * 1000),
    });
    await ctx.firestore().doc("uniqsnap_views/snap-1_student-a").set({
      id: "snap-1_student-a",
      snapId: "snap-1",
      viewerId: "student-a",
      senderId: "student-a",
      universityId: "uni-a",
      viewedAt: new Date(),
    });
    // Exact fixtures for the Student App story-tray query. No recipientId on
    // the university-scoped rows: a bare field read in the rules would error.
    await ctx.firestore().doc("uniqsnap/snap-university-a").set({
      id: "snap-university-a",
      senderId: "student-c",
      universityId: "uni-a",
      audience: "university",
      mediaType: "photo",
      status: "active",
      createdAt: new Date(),
      expiresAt: new Date(Date.now() + 60 * 60 * 1000),
    });
    await ctx.firestore().doc("uniqsnap/snap-university-b").set({
      id: "snap-university-b",
      senderId: "student-d",
      universityId: "uni-b",
      audience: "university",
      mediaType: "photo",
      status: "active",
      createdAt: new Date(),
      expiresAt: new Date(Date.now() + 60 * 60 * 1000),
    });
    await ctx.firestore().doc("uniqsnap/snap-legacy-no-recipient").set({
      id: "snap-legacy-no-recipient",
      universityId: "uni-a",
      audience: "university",
      mediaType: "photo",
      status: "active",
      createdAt: new Date(),
      expiresAt: new Date(Date.now() + 60 * 60 * 1000),
    });
    await ctx.firestore().doc("uniqsnap/snap-expired-a").set({
      id: "snap-expired-a",
      senderId: "student-c",
      universityId: "uni-a",
      audience: "university",
      mediaType: "photo",
      status: "expired",
      createdAt: new Date(),
      expiresAt: new Date(Date.now() - 1000),
    });
    await ctx.firestore().doc("community_posts/post-a").set({
      authorId: "student-a", universityId: "uni-a", scope: "university", status: "published",
    });
    await ctx.firestore().doc("community_posts/post-b").set({
      authorId: "student-b", universityId: "uni-b", scope: "university", status: "published",
    });
    await ctx.firestore().doc("community_comments/c1").set({
      postId: "post-a", authorId: "student-a", universityId: "uni-a", status: "published",
    });
    await ctx.firestore().doc("community_comments/c2").set({
      postId: "post-a", authorId: "student-b", universityId: "uni-b", status: "published",
    });
    await ctx.firestore().doc("community_reactions/r1").set({
      postId: "post-a", userId: "student-a", universityId: "uni-a",
    });
    await ctx.firestore().doc("community_reactions/r2").set({
      postId: "post-a", userId: "student-b", universityId: "uni-b",
    });
    // The assertions below create these IDs; reset them so repeated emulator
    // runs stay deterministic instead of turning create into an update.
    await ctx.firestore().doc("community_reactions/r3").delete();
    await ctx.firestore().doc("community_reactions/r4").delete();
  });

  const student = testEnv.authenticatedContext("student-a").firestore();
  const otherStudent = testEnv.authenticatedContext("student-b").firestore();
  const sameUniStudent = testEnv.authenticatedContext("student-c").firestore();
  const superAdmin = testEnv.authenticatedContext("super").firestore();
  const platformAdmin = testEnv.authenticatedContext("platform").firestore();
  const uniAdminA = testEnv.authenticatedContext("uni-admin-a").firestore();
  const uniAdminB = testEnv.authenticatedContext("uni-admin-b").firestore();
  const guest = testEnv.unauthenticatedContext().firestore();

  // --- User privacy and tenant isolation ---
  await assertSucceeds(student.doc("users/student-a").get());
  await assertFails(student.doc("users/student-b").get());
  await assertSucceeds(superAdmin.doc("users/student-b").get());
  await assertFails(guest.doc("users/student-a").get());

  await assertSucceeds(
    uniAdminA.doc("users/student-a").update({ displayName: "Updated" }),
  );
  await assertFails(
    uniAdminA.doc("users/student-b").update({ displayName: "Cross tenant" }),
  );
  await assertFails(
    student.doc("users/student-a").update({ role: "super_admin" }),
  );

  // --- Privilege escalation ---
  await assertFails(
    platformAdmin.doc("users/escalate-me").update({ role: "super_admin" }),
  );
  await assertFails(
    uniAdminA.doc("users/escalate-me").update({ role: "university_admin" }),
  );
  await assertSucceeds(
    superAdmin.doc("users/escalate-me").update({ role: "university_admin" }),
  );
  await assertSucceeds(
    platformAdmin.doc("users/escalate-me").update({ displayName: "Renamed" }),
  );

  // --- UniqSnap metadata (Worker-owned writes; same-university stories) ---
  const snapRef = student.doc("uniqsnap/snap-1");
  await assertSucceeds(snapRef.get());
  await assertSucceeds(sameUniStudent.doc("uniqsnap/snap-1").get());
  await assertFails(otherStudent.doc("uniqsnap/snap-1").get());
  await assertFails(guest.doc("uniqsnap/snap-1").get());
  await assertSucceeds(superAdmin.doc("uniqsnap/snap-1").get());
  await assertFails(
    snapRef.set({ id: "snap-1", senderId: "student-a", universityId: "uni-a" }),
  );
  await assertFails(snapRef.update({ status: "expired", deletionStatus: "deleted" }));
  await assertFails(
    student.doc("uniqsnap/snap-2").set({
      id: "snap-2",
      senderId: "student-a",
      universityId: "uni-a",
      audience: "university",
      status: "active",
    }),
  );

  const viewRef = student.doc("uniqsnap_views/snap-1_student-a");
  await assertSucceeds(viewRef.get());
  await assertSucceeds(superAdmin.doc("uniqsnap_views/snap-1_student-a").get());
  await assertFails(otherStudent.doc("uniqsnap_views/snap-1_student-a").get());
  await assertFails(
    student.doc("uniqsnap_views/forged-view").set({
      id: "forged-view",
      snapId: "snap-1",
      viewerId: "student-a",
    }),
  );
  await assertFails(viewRef.update({ viewedAt: new Date() }));
  await assertFails(snapRef.delete());
  await assertFails(viewRef.delete());

  // --- Exact Student App story-tray query: tenant + audience + status ---
  const storyTray = (db, universityId) =>
    db.collection("uniqsnap")
      .where("universityId", "==", universityId)
      .where("audience", "==", "university")
      .where("status", "==", "active")
      .orderBy("createdAt", "desc");

  const trayA = await assertSucceeds(storyTray(student, "uni-a").get());
  const idsA = trayA.docs.map((doc) => doc.id);
  assert(idsA.includes("snap-university-a"), "uni-a student must see the active uni-a snap");
  assert(idsA.includes("snap-legacy-no-recipient"), "a missing recipientId must not error");
  assert(!idsA.includes("snap-university-b"), "uni-b snap leaked into uni-a tray");
  assert(!idsA.includes("snap-expired-a"), "expired snap leaked into the active tray");
  await assertFails(storyTray(otherStudent, "uni-a").get());
  const trayB = await assertSucceeds(storyTray(otherStudent, "uni-b").get());
  assert(trayB.docs.some((doc) => doc.id === "snap-university-b"));
  assert(!trayB.docs.some((doc) => doc.id === "snap-university-a"));
  await assertSucceeds(sameUniStudent.doc("uniqsnap/snap-university-a").get());
  await assertFails(otherStudent.doc("uniqsnap/snap-university-a").get());
  await assertSucceeds(student.doc("uniqsnap/snap-legacy-no-recipient").get());

  // --- Server-only collections ---
  await assertFails(student.collection("deletion_jobs").get());
  await assertSucceeds(superAdmin.collection("deletion_jobs").get());
  await assertFails(
    superAdmin.collection("deletion_jobs").doc("job-1").set({ status: "pending" }),
  );
  await assertFails(student.collection("audit_logs").get());
  await assertSucceeds(superAdmin.collection("audit_logs").get());
  await assertFails(
    superAdmin.collection("audit_logs").doc("log-1").set({ action: "forged" }),
  );

  // --- Public catalogue/content and v2 listing reads ---
  await assertSucceeds(guest.doc("service_categories/food").get());
  await assertSucceeds(guest.doc("food_categories/breakfast").get());
  await assertSucceeds(guest.doc("banners/banner-active").get());
  await assertFails(student.doc("banners/banner-inactive").get());
  await assertSucceeds(guest.doc("announcements/ann-published").get());
  await assertFails(guest.doc("announcements/ann-draft").get());
  await assertSucceeds(guest.doc("service_listings/listing-approved").get());
  await assertFails(guest.doc("service_listings/listing-pending").get());
  // Client streams must include the exact rule predicate in the query; an
  // unfiltered collection read is denied as soon as a draft/inactive doc exists.
  await assertSucceeds(student.collection("banners").where("status", "==", "active").get());
  await assertFails(student.collection("banners").get());
  await assertSucceeds(student.collection("announcements").where("status", "==", "published").get());
  await assertFails(student.collection("announcements").get());

  // --- Worker-only writes ---
  await assertFails(student.doc("service_listings/listing-approved").update({ approvalStatus: "approved" }));
  await assertFails(student.doc("banners/banner-active").update({ status: "inactive" }));
  await assertFails(platformAdmin.doc("announcements/ann-published").update({ status: "draft" }));
  await assertFails(student.doc("provider_profiles/student-a").update({ approved: true }));
  await assertFails(student.doc("roles/new-role").set({ permissions: ["*"] }));

  // --- Tenant-scoped community and owner-only inboxes ---
  await assertSucceeds(student.doc("community_posts/post-a").get());
  await assertFails(student.doc("community_posts/post-b").get());
  await assertSucceeds(student.doc("community_comments/c1").get());
  await assertFails(student.doc("community_comments/c2").get());
  await assertSucceeds(
    student.collection("community_comments").where("postId", "==", "post-a").where("universityId", "==", "uni-a").get(),
  );
  await assertFails(
    student.collection("community_comments").where("postId", "==", "post-a").where("universityId", "==", "uni-b").get(),
  );
  await assertSucceeds(
    student.collection("community_reactions").where("postId", "==", "post-a").where("universityId", "==", "uni-a").get(),
  );
  await assertFails(
    student.collection("community_reactions").where("postId", "==", "post-a").where("universityId", "==", "uni-b").get(),
  );
  await assertSucceeds(student.doc("notifications/n1").get());
  await assertFails(student.doc("notifications/n2").get());
  await assertFails(student.doc("notifications/n1").update({ title: "forged" }));
  await assertSucceeds(student.doc("community_reactions/r3").set({ userId: "student-a", postId: "post-a" }));
  await assertFails(student.doc("community_reactions/r4").set({ userId: "student-b", postId: "post-a" }));
  await assertSucceeds(student.doc("notification_preferences/student-a").get());
  await assertFails(student.doc("notification_preferences/student-b").get());
  await assertFails(student.doc("notification_preferences/student-a").update({ messages: false }));
  await assertFails(student.doc("notifications/broadcast-legacy").get());

  console.log("Firestore rules tests: all checks passed");
}

try {
  await run();
} finally {
  await testEnv.cleanup();
}
