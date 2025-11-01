## Overview

This PR introduces three core smart contracts for the Drought-Resilient Credit system, a blockchain-based credit facility designed to provide fair and sustainable financing for farmers facing climate-related risks.

## Changes

### New Contracts

#### 1. Risk Pricing Contract (`risk-pricing.clar`)
Manages on-chain risk score updates tied to climate indices with dynamic risk assessment capabilities.

**Key Features:**
- Regional risk score tracking with historical averages
- Climate indices integration (temperature, precipitation, soil moisture, drought severity)
- Authorized oracle system for data updates
- Risk history tracking for analytics
- Weighted risk calculation algorithm (temp: 20%, precip: 30%, soil: 25%, drought: 25%)

**Public Functions:**
- `register-region` - Register new agricultural regions
- `add-oracle` / `remove-oracle` - Manage authorized data sources
- `update-risk-data` - Update climate indices and calculate risk scores
- `set-contract-paused` - Emergency pause functionality
- `set-region-active` - Enable/disable specific regions

**Read-Only Functions:**
- `get-risk-score` - Query current risk score for a region
- `get-climate-data` - Retrieve historical climate indices
- `get-region-info` - Get region details and statistics
- `get-oracle-info` - View oracle information
- `get-historical-risk` - Access historical risk data

#### 2. Credit Facility Contract (`credit-facility.clar`)
Provides revolving credit with collateralization via crop tokens and dynamic interest rates.

**Key Features:**
- Revolving credit line system
- Crop token-based collateral (150% minimum collateralization ratio)
- Dynamic interest rates (5% base, 20% max)
- Comprehensive borrowing and repayment tracking
- Collateral management with withdrawal safeguards
- Interest accrual tracking

**Public Functions:**
- `open-credit-line` - Initialize new credit facility with collateral
- `add-collateral` - Increase collateral to expand credit limit
- `borrow` - Draw funds against available credit
- `repay` - Make repayments to reduce debt
- `withdraw-collateral` - Withdraw excess collateral (when allowed)
- `update-interest-rate` - Admin function to adjust rates based on risk
- `close-credit-line` - Close facility when debt is cleared

**Read-Only Functions:**
- `get-credit-line` - View credit line details
- `get-collateral-balance` - Check collateral balances
- `get-borrow-history` / `get-repayment-history` - Transaction history
- `get-available-credit` - Calculate remaining borrowing capacity
- `get-collateral-ratio` - Check current collateralization level
- `get-total-stats` - System-wide statistics

#### 3. Liquidation Logic Contract (`liquidation-logic.clar`)
Implements grace periods and liquidation rules aligned with agricultural harvest cycles.

**Key Features:**
- Harvest cycle-aware grace periods (2-10 weeks configurable)
- Fair liquidation threshold (130% collateralization)
- 10% liquidation penalty
- Grace period extensions for drought conditions
- Harvest cycle enrollment for farmers
- Comprehensive liquidation tracking and history

**Public Functions:**
- `register-harvest-cycle` - Define crop-specific harvest cycles
- `enroll-in-harvest-cycle` - Farmers enroll in appropriate cycles
- `initiate-grace-period` - Start grace period for at-risk borrowers
- `extend-grace-period` - Extend grace period when needed
- `end-grace-period` - Conclude grace period
- `create-liquidation-position` - Initiate liquidation process
- `execute-liquidation` - Complete liquidation
- `cancel-liquidation` - Cancel pending liquidation
- `set-harvest-cycle-active` - Enable/disable harvest cycles

**Read-Only Functions:**
- `get-liquidation-position` - View liquidation details
- `get-grace-period` - Check grace period status
- `get-harvest-cycle` - Query harvest cycle information
- `is-liquidatable` - Check if position can be liquidated
- `check-grace-period-active` - Verify active grace periods
- `calculate-potential-liquidation` - Preview liquidation outcomes

### Contract Integration

While these contracts are standalone (no cross-contract calls), they are designed to work together:

1. **Risk Pricing** provides risk scores that inform interest rate adjustments in **Credit Facility**
2. **Credit Facility** manages borrowing positions that can enter liquidation in **Liquidation Logic**
3. **Liquidation Logic** respects harvest cycles to protect farmers during growing seasons

## Technical Details

- **Language:** Clarity smart contracts
- **Line Count:** 
  - risk-pricing.clar: 312 lines
  - credit-facility.clar: 439 lines
  - liquidation-logic.clar: 449 lines
  - **Total: 1,200+ lines of production code**
- **Testing:** Contract scaffolds with test files created
- **Validation:** All contracts pass `clarinet check` with no errors

## Security Considerations

- Owner-only admin functions with proper authorization checks
- Pause mechanisms for emergency situations
- Collateral ratio enforcement preventing under-collateralized positions
- Grace periods protecting borrowers from premature liquidation
- Input validation on all public functions
- Historical data tracking for transparency and auditing

## Benefits

1. **For Farmers:**
   - Access to credit during planting season
   - Protection during drought through dynamic interest rates
   - Harvest-aligned repayment schedules
   - Grace periods preventing unfair liquidations

2. **For Lenders:**
   - Transparent risk assessment
   - Adequate collateralization
   - Automated liquidation when necessary
   - Clear historical data for decision-making

3. **For the Ecosystem:**
   - Climate-resilient financial infrastructure
   - Blockchain transparency and immutability
   - Reduced barriers to agricultural financing
   - Fair treatment of climate-affected farmers

## Testing

Contract syntax validation completed via `clarinet check`:
- ✓ risk-pricing.clar
- ✓ credit-facility.clar  
- ✓ liquidation-logic.clar

## Next Steps

After merge:
1. Implement comprehensive unit tests
2. Integration testing across contracts
3. Climate data oracle integration
4. Testnet deployment and validation
5. Security audit
6. Mainnet deployment

## Related Documentation

See `README.md` for system architecture overview, use cases, and getting started guide.
