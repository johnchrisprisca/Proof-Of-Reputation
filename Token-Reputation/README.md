# Reputation-Based Identity Protocol

A decentralized identity verification system built on Stacks blockchain that uses stake-based reputation mechanics to prevent sybil attacks through economic incentives and social validation.

## Overview

This protocol enables users to build verifiable identities without centralized authorities. Participants lock collateral tokens, receive endorsements from verified peers, and accumulate reputation scores that decay over time to ensure continued engagement.

## Core Concepts

### Stake-Based Participation

Users must lock a minimum amount of STX tokens as collateral to participate in the network. This economic commitment creates accountability and discourages malicious behavior.

### Endorsement System

Verified participants can endorse other users, with endorsements weighted by the endorser's reputation. This creates a web of trust that helps identify legitimate participants.

### Reputation Scoring

Reputation is calculated based on:
- Amount of staked collateral
- Number and quality of received endorsements
- Time-based decay to encourage ongoing participation

### Verification Status

Users achieve verified status by meeting requirements for:
- Minimum stake threshold
- Required number of endorsements
- Recent activity within expiry period
- No active suspension

## Key Features

### Economic Security

- Minimum stake requirement prevents low-cost sybil attacks
- Time-locked withdrawals ensure commitment
- Stake transfers between verified users

### Social Validation

- Reputation-weighted endorsements
- Cooldown periods prevent endorsement spam
- Self-endorsement prevention

### Reputation Decay

- Daily decay rate keeps scores current
- Encourages ongoing participation
- Prevents inactive accounts from maintaining high reputation

### Governance Controls

- Adjustable protocol parameters
- Account suspension mechanism
- Violation reporting system for high-reputation users
- Admin transfer capability

## Protocol Parameters

### Default Values

- Minimum stake requirement: 1,000,000 micro-STX
- Endorsements needed for verification: 3
- Endorsement cooldown: 144 blocks (approximately 24 hours)
- Reputation decay per day: 10%
- Verification expiry: 4,320 blocks (approximately 30 days)
- Maximum reputation score: 1,000
- Minimum reporter reputation: 500

### Reputation Calculation

Base reputation is calculated from:
- Stake factor: (locked amount / minimum stake) * 30
- Endorsement contribution: (total endorsements * 10) * 20

This base is then reduced by time-based decay:
- Decay percentage: min(100, decay rate per day * days elapsed)
- Final score: (base reputation * (100 - decay percentage)) / 100

## Public Functions

### User Operations

**deposit-stake (amount uint) (lock-duration uint)**
- Locks STX tokens as collateral
- Parameters specify amount and lock duration in blocks
- Increases reputation score
- Returns: (ok true) on success

**withdraw-stake (amount uint)**
- Withdraws unlocked collateral after lock period
- Must maintain minimum stake or withdraw completely
- Returns: (ok true) on success

**endorse-participant (target principal)**
- Provides reputation-weighted endorsement to another user
- Requires minimum stake and no suspension
- Subject to cooldown period between endorsements
- Returns: (ok true) on success

**transfer-stake (recipient principal) (amount uint)**
- Transfers stake between verified participants
- Sender must maintain minimum stake or transfer all
- Both parties' reputations updated
- Returns: (ok true) on success

**refresh-reputation (target principal)**
- Manually triggers reputation recalculation
- Useful for updating decay
- Returns: (ok reputation-score) on success

**report-violation (suspected-account principal) (evidence string-utf8)**
- Allows high-reputation users to report suspicious behavior
- Requires minimum reputation of 500
- Evidence logged on-chain for review
- Returns: (ok true) on success

### Read-Only Functions

**is-verified (account principal)**
- Checks if account meets all verification requirements
- Returns: boolean

**get-reputation (account principal)**
- Returns current reputation score with decay applied
- Returns: uint

**get-stake (account principal)**
- Returns stake information including locked amount and unlock height
- Returns: {locked-amount: uint, unlock-height: uint}

**get-endorsements (account principal)**
- Returns endorsement statistics
- Returns: {total-endorsements: uint, last-endorsement-height: uint}

**is-suspended (account principal)**
- Checks suspension status
- Returns: boolean

**get-endorsement-threshold()**
- Returns current endorsement requirement for verification
- Returns: uint

### Administrative Functions

**set-endorsement-threshold (new-value uint)**
- Updates minimum endorsements required for verification
- Admin only

**set-minimum-stake (new-value uint)**
- Adjusts minimum stake requirement
- Admin only

**set-decay-rate (new-percentage uint)**
- Changes daily reputation decay rate (0-100)
- Admin only

**suspend-account (target principal) (reason string-utf8)**
- Suspends account with documented reason
- Admin only
- Cannot suspend administrator

**unsuspend-account (target principal)**
- Removes suspension from account
- Admin only

**transfer-admin (new-admin principal)**
- Transfers administrative privileges
- Admin only

**initialize-protocol (admin principal)**
- Sets initial administrator
- Can only be called by current administrator

## Error Codes

- ERR-UNAUTHORIZED-ACCESS (u1): Caller lacks required permissions
- ERR-DUPLICATE-ENDORSEMENT (u2): Unused in current implementation
- ERR-INSUFFICIENT-STAKE (u3): Stake below minimum requirement
- ERR-TIMELOCK-ACTIVE (u4): Lock period not yet expired
- ERR-SELF-ENDORSEMENT-FORBIDDEN (u5): Cannot endorse own account
- ERR-ACCOUNT-SUSPENDED (u6): Account is currently suspended
- ERR-REPUTATION-TOO-LOW (u7): Reputation below required threshold
- ERR-VERIFICATION-FAILED (u8): Unused in current implementation
- ERR-INVALID-PARAMETER (u9): Invalid function parameter
- ERR-ARITHMETIC-OVERFLOW (u10): Calculation exceeded maximum value
- ERR-INVALID-PRINCIPAL (u11): Invalid or forbidden principal address
- ERR-INVALID-TEXT-INPUT (u12): Empty or invalid text input

## Security Considerations

### Sybil Resistance

Economic cost of staking multiple identities combined with social validation requirements makes sybil attacks expensive and detectable.

### Centralization Risks

Single administrator has significant control. Consider implementing multi-sig or DAO governance for production deployment.

### Reputation Gaming

Cooldown periods and reputation decay mitigate circular endorsement schemes and inactive high-reputation accounts.

### Suspension Power

Administrator can suspend accounts, which could be abused. Implement transparent governance and appeal mechanisms.

## Usage Examples

### Becoming a Verified Participant

1. Deposit minimum stake with lock duration
2. Receive endorsements from at least 3 verified users
3. Maintain stake and endorsement activity within expiry period
4. Check verification status with is-verified function

### Building Reputation

1. Increase stake amount for higher base reputation
2. Receive endorsements from high-reputation users
3. Regularly refresh reputation to account for decay
4. Maintain active participation to prevent expiry

### Endorsing Others

1. Ensure your stake meets minimum requirement
2. Verify target account is not suspended
3. Wait for cooldown period if previously endorsed
4. Call endorse-participant function