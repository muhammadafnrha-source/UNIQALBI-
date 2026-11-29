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
  });

  const student = testEnv.authenticatedContext("student-a").firestore();
  const otherStudent = testEnv.authenticatedContext("student-b").firestore();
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

  // --- UniqSnap metadata ---
  const snapRef = testEnv
    .authenticatedContext("student-a")
    .firestore()
    .doc("uniqsnap/snap-1");
  await assertSucceeds(
    snapRef.set({
      id: "snap-1",
      senderId: "student-a",
      recipientId: "student-b",
      status: "sent",
      r2Key: "uniqsnap/pending/student-a/snap-1.jpg",
      createdAt: new Date(),
    }),
  );
  await assertFails(guest.doc("uniqsnap/snap-1").get());
  await assertSucceeds(otherStudent.doc("uniqsnap/snap-1").get());
  await assertSucceeds(student.doc("uniqsnap/snap-1").get());
  await assertFails(
    otherStudent
      .doc("uniqsnap/snap-1")
      .update({ senderId: "student-b", status: "viewed" }),
  );
  await assertSucceeds(
    otherStudent.doc("uniqsnap/snap-1").update({ status: "viewed", deletionStatus: "deleted" }),
  );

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

  console.log("Firestore rules tests: 23 checks passed");
}

try {
  await run();
} finally {
  await testEnv.cleanup();
}
