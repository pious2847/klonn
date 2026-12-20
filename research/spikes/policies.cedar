// HMS authorization spike — policy layer (ABAC + default deny).
// Cedar semantics used: implicit deny when no permit matches; an explicit
// forbid ALWAYS overrides any permit. Identifiers are UUID-shaped, never reused.
// Annotations (@id, @facility, @field) are metadata for the admin console and audit log.

// ---------------------------------------------------------------------------
// BASE PERMITS — role templates scoped to a facility domain.
// Entity store supplies: User{roleTemplate, facility, org, active, mfa},
// Context supplies: purposeOfUse, trustedDevice, time, policyVersion.
// Relationship scope (care team, managing org) is supplied by the graph engine
// as entity parents: Patient is in CareTeam::"<teamId>" etc.
// ---------------------------------------------------------------------------

@id("perm-treatment-record")
@facility("any")
permit (
  principal is User,
  action == Action::"viewRecord",
  resource is Patient
)
when {
  principal.active
  && principal.roleTemplate in [RoleTemplate::"nurse", RoleTemplate::"physician", RoleTemplate::"lab_scientist", RoleTemplate::"pharmacist"]
  && principal.facility == resource.facility
  && context.purposeOfUse == "treatment"
  && principal in resource.careTeam
};

@id("perm-treatment-sensitive")
@field("sensitive")
permit (
  principal is User,
  action == Action::"viewSensitive",
  resource is Patient
)
when {
  principal.active
  && principal.facility == resource.facility
  && context.purposeOfUse == "treatment"
  && (principal in resource.careTeam || principal == resource.primaryProvider)
  && principal.roleTemplate in [RoleTemplate::"physician", RoleTemplate::"nurse"]
};

@id("perm-facility-metadata")
@facility("scoped")
permit (
  principal is User,
  action == Action::"viewFacilityMetadata",
  resource is Facility
)
when {
  principal.active && principal == resource.director
};

@id("perm-billing-record")
@facility("org")
permit (
  principal is User,
  action == Action::"viewRecord",
  resource is Patient
)
when {
  principal.active
  && principal.roleTemplate == RoleTemplate::"biller"
  && principal.org == resource.org
  && context.purposeOfUse == "billing"
  && resource.sensitivity != "behavioral_health"
};

@id("perm-emergency-breakglass")
permit (
  principal is User,
  action == Action::"viewRecord",
  resource is Patient
)
when {
  principal.active
  && context.breakGlass.active
  && context.breakGlass.resourceId == resource.id
  && context.breakGlass.expiresAt > context.time.now
  && context.breakGlass.mfaVerified
};

// ---------------------------------------------------------------------------
// FORBIDS — hard boundaries. These always win, even against break-glass.
// ---------------------------------------------------------------------------

@id("forbid-billing-behavioral")
@field("behavioral_health")
forbid (
  principal,
  action,
  resource
)
when {
  context.purposeOfUse == "billing" && resource.sensitivity == "behavioral_health"
};

@id("forbid-untrusted-device")
forbid (principal, action, resource)
unless { context.trustedDevice };

@id("forbid-inactive-user")
forbid (principal, action, resource)
unless { principal.active };

@id("forbid-expired-policy")
forbid (principal, action, resource)
when { context.policyStale == true && context.purposeOfUse != "emergency" };

// Facility boundary can be crossed by a valid, scoped, unexpired break-glass
// grant. The TENANT boundary below is absolute and has no such override.
@id("forbid-facility-mismatch")
forbid (principal, action, resource)
when {
  resource is Patient && principal.facility != resource.facility
}
unless {
  context.breakGlass.active
  && context.breakGlass.resourceId == resource.id
  && context.breakGlass.expiresAt > context.time.now
  && context.breakGlass.mfaVerified
};

@id("forbid-cross-tenant")
forbid (principal, action, resource)
when {
  resource is Patient && principal.org != resource.org
};

// MFA is required for all sensitive-field access, including break-glass.
@id("forbid-sensitive-no-mfa")
forbid (principal, action, resource)
when {
  action == Action::"viewSensitive" && !(context.authentication.mfaVerified)
};
