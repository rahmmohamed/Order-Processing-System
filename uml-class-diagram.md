# OrderFlow – UML Class Diagram

**Project:** OrderFlow – Order Processing System
**Version:** V1 (core domain model, aligned with Business Rules v1.0)
**Status:** Design document – no implementation yet

## 1. Description

This document describes the core domain model of OrderFlow V1 as a UML class diagram. It covers customers, orders, order items, products, inventory and payments, together with the enumerations that define their states.

Business rules are referenced by their official identifiers (**BR-01 … BR-16**, Business Rules v1.0). Items marked **Confirmed** come from the approved business rules. Items marked **Proposed** are design suggestions that have not been approved. Section 8 lists open questions that the approved rules do not answer.

## 2. Class Diagram

```mermaid
classDiagram
    direction LR

    class Customer {
        -Long id
        -String email
        -String passwordHash
        -String firstName
        -String lastName
        -UserRole role
        -LocalDateTime createdAt
    }

    class Order {
        -Long id
        -String orderNumber
        -OrderStatus status
        -BigDecimal totalAmount
        -LocalDateTime createdAt
        -LocalDateTime updatedAt
        -LocalDateTime cancelledAt
        +calculateTotal() BigDecimal
        +confirm() void
        +cancel() void
    }

    class OrderItem {
        -Long id
        -Integer quantity
        -BigDecimal unitPrice
        -BigDecimal subtotal
        +calculateSubtotal() BigDecimal
    }

    class Product {
        -Long id
        -String name
        -String description
        -BigDecimal currentPrice
        -Boolean active
    }

    class Inventory {
        -Long id
        -Integer physicalStock
        -Integer reservedStock
        +getAvailableStock() Integer
        +reserve(quantity Integer) void
        +release(quantity Integer) void
        +deductReserved(quantity Integer) void
        +adjustPhysicalStock(quantity Integer) void
    }

    class Payment {
        -Long id
        -String paymentReference
        -BigDecimal amount
        -PaymentStatus status
        -String idempotencyKey
        -LocalDateTime createdAt
        -LocalDateTime processedAt
        +process() void
    }

    class UserRole {
        <<enumeration>>
        CUSTOMER
        ADMIN
    }

    class OrderStatus {
        <<enumeration>>
        PENDING_PAYMENT
        CONFIRMED
        PROCESSING
        SHIPPED
        DELIVERED
        CANCELLED
    }

    class PaymentStatus {
        <<enumeration>>
        PENDING
        SUCCESS
        FAILED
        UNKNOWN
        REFUNDED
    }

    Customer "1" --> "0..*" Order : places
    Order "1" *-- "1..*" OrderItem : contains
    OrderItem "*" --> "1" Product : references
    Product "1" *-- "1" Inventory : has
    Order "1" --> "0..*" Payment : paid by

    Customer ..> UserRole : role
    Order ..> OrderStatus : status
    Payment ..> PaymentStatus : status
```

## 3. Entities

| Entity | Responsibility |
|---|---|
| **Customer** | An authenticated user of the system. The `role` attribute (`CUSTOMER` or `ADMIN`) drives authorization (BR-01, BR-11, BR-13). `passwordHash` stores a hash only, never a plain-text password. |
| **Order** | A customer's purchase request with its lifecycle `status` and `totalAmount`. `calculateTotal()` sums `unitPrice × quantity` over its items (BR-15). `confirm()` moves it to `CONFIRMED` after successful payment (BR-06). `cancel()` moves it to `CANCELLED` and records `cancelledAt` (BR-07, BR-10). |
| **OrderItem** | One product line of an order. `unitPrice` is a snapshot of the product price at order creation (BR-09). `quantity` must be strictly positive (BR-03). `subtotal = unitPrice × quantity`, computed by `calculateSubtotal()`. |
| **Product** | A catalog item. Only products with `active = true` can be ordered (BR-02). `currentPrice` may change over time without affecting existing orders. |
| **Inventory** | Stock record of one product. Separates `physicalStock` (units in the warehouse) from `reservedStock` (units held for pending orders). `availableStock = physicalStock − reservedStock`. |
| **Payment** | A payment attempt for an order, processed by the V1 internal simulator (BR-14). `idempotencyKey` prevents duplicate processing (BR-08). `paymentReference` identifies the payment. |

### Inventory operations

| Method | Intended behaviour |
|---|---|
| `getAvailableStock()` | Returns `physicalStock − reservedStock`. |
| `reserve(quantity)` | Increases `reservedStock`. Rejected if `quantity > availableStock` (BR-05). Called at order creation, before payment (BR-04). |
| `release(quantity)` | Decreases `reservedStock`, immediately on failed payment (BR-07). |
| `deductReserved(quantity)` | On successful payment, decreases both `reservedStock` and `physicalStock` by `quantity` (BR-06). |
| `adjustPhysicalStock(quantity)` | Admin-only correction of `physicalStock` (BR-11). Rejected if the result would fall below `reservedStock` (BR-12). |

### Enumerations

- **UserRole:** `CUSTOMER`, `ADMIN`.
- **OrderStatus:** `PENDING_PAYMENT`, `CONFIRMED`, `PROCESSING`, `SHIPPED`, `DELIVERED`, `CANCELLED`.
- **PaymentStatus:** `PENDING`, `SUCCESS`, `FAILED`, `UNKNOWN` (uncertain outcome), `REFUNDED`.

## 4. Relationships and Cardinalities

| Relationship | Cardinality | Type | Meaning |
|---|---|---|---|
| Customer → Order | 1 to 0..* | Association | A customer may have no orders or many. Every order belongs to exactly one customer (BR-13). |
| Order → OrderItem | 1 to 1..* | Composition | An order has at least one item (BR-03). Items cannot exist without their order. |
| OrderItem → Product | * to 1 | Association | Many items may reference the same product. Each item references exactly one product. The product is not owned by the item. |
| Product → Inventory | 1 to 1 | Composition | Each product has exactly one inventory record, which cannot exist without it. |
| Order → Payment | 1 to 0..* | Association | An order may have no payment yet, or several records. At most one may reach `SUCCESS` (BR-08). |
| Customer ..> UserRole, Order ..> OrderStatus, Payment ..> PaymentStatus | n/a | Dependency | Attribute types of enumerations. |

## 5. Business Rules (Confirmed, v1.0)

| ID | Rule | Modelled by |
|---|---|---|
| BR-01 | Only authenticated users can place orders, manage their carts or access their order history. | Customer, security layer |
| BR-02 | Only active products with sufficient available inventory can be ordered. | `Product.active`, `Inventory.getAvailableStock()` |
| BR-03 | An order contains one or more products; each quantity is strictly positive. | Order 1 → 1..* OrderItem, `OrderItem.quantity > 0` |
| BR-04 | Inventory is reserved at order creation, before payment is processed. | `Inventory.reserve()` |
| BR-05 | Available inventory never becomes negative, even under simultaneous orders. | `reserve()` validation, concurrency control (section 6) |
| BR-06 | Successful payment sets the order to `CONFIRMED` and permanently deducts reserved stock from physical stock. | `Order.confirm()`, `Inventory.deductReserved()` |
| BR-07 | Failed payment sets the order to `CANCELLED` and immediately releases all reserved inventory. | `Order.cancel()`, `Inventory.release()` |
| BR-08 | An order cannot be successfully paid more than once; duplicate requests must not create duplicate charges. | `Payment.idempotencyKey`, status checks |
| BR-09 | Each order item keeps the product's unit price from order creation. | `OrderItem.unitPrice` |
| BR-10 | Customers can request cancellation at any time. Before shipment, eligible orders can be cancelled and refunded when necessary. After shipment or delivery, a return/refund workflow applies. | `Order.cancel()`, `PaymentStatus.REFUNDED` |
| BR-11 | Only administrators can create, modify or adjust product inventory. | `UserRole.ADMIN`, `adjustPhysicalStock()` |
| BR-12 | Administrators cannot reduce physical stock below reserved stock. | `adjustPhysicalStock()` validation |
| BR-13 | Customers access only their own orders; administrators can access all orders. | Customer → Order ownership, `UserRole`, authorization layer |
| BR-14 | V1 uses an internal payment simulator returning `SUCCESS` or `FAILED`; no real transactions. | `Payment.process()` |
| BR-15 | Order total = sum of item `unitPrice × quantity`, using prices stored in order items. | `Order.calculateTotal()` |
| BR-16 | Order creation and all inventory reservations are handled consistently; if one product cannot be reserved, the entire reservation is rolled back. | Transaction boundary (section 6) |

### Architecture decisions (Confirmed)

- `BigDecimal` for all monetary values; `LocalDateTime` for all timestamps.
- Historical prices are kept in `OrderItem`.
- `physicalStock`, `reservedStock` and `availableStock` are distinct concepts. `availableStock` is derived, not stored.
- `PaymentStatus.UNKNOWN` represents uncertain payment outcomes.
- No additional entities beyond those listed. `Shipment` is intentionally excluded.

## 6. Concurrency, Transactions and Idempotency

The requirements are **Confirmed** (BR-05, BR-08, BR-16). The mechanisms below are **Proposed** and need approval.

**Atomic order creation (BR-16).** Creating the order, its items and all inventory reservations happens in one transaction. If any product cannot be reserved, everything is rolled back and no partial order or reservation remains.

**Concurrent stock access (BR-05, BR-12).** Two simultaneous orders must never reserve the same last unit. *Proposed:* optimistic locking (version column) or pessimistic row locks on `Inventory`, plus a database `CHECK` constraint such as `reservedStock <= physicalStock`. Locks should be acquired in a consistent order (for example by product id) to avoid deadlocks in multi-product orders.

**Payment idempotency (BR-08).** Repeating a payment request must return the original result and not create a second charge. *Proposed:* unique constraint on `idempotencyKey`, and a check that the order has no `SUCCESS` payment before processing.

**Payment outcome handling.**
- `SUCCESS` (BR-06): confirm the order and deduct reserved stock in one transaction.
- `FAILED` (BR-07): cancel the order and release reservations in one transaction.
- `UNKNOWN`: the V1 simulator returns only `SUCCESS` or `FAILED` (BR-14), so `UNKNOWN` is not produced in V1. Its handling is undefined (section 8).

## 7. Scope Limitations and Future Extensions

**Out of scope for V1 model:**
- Shipment entity and tracking (`SHIPPED` and `DELIVERED` statuses exist, but no shipment model).
- Return/refund workflow after shipment or delivery (BR-10 requires it, but no entity is approved for it).
- Cart entity (BR-01 mentions carts; no Cart class was requested).
- External payment gateways (V1 uses an internal simulator).
- Product categories, discounts, taxes, shipping costs, multiple currencies.

**Possible future extensions (Proposed, not approved):**
- `Shipment` entity linked to `Order`.
- A return/refund entity or workflow for orders after shipment.
- `Cart` and `CartItem` entities.
- Real payment provider integration with reconciliation of `UNKNOWN` payments.
- Reservation expiry for unpaid orders.
- Audit log of inventory movements.

## 8. Open Questions and Inconsistencies

Business Rules v1.0 resolved several earlier questions: BR-10 now defines pre- and post-shipment cancellation, BR-13 grants administrators access to all orders, BR-03 adds positive quantities, and BR-14 limits the simulator to `SUCCESS`/`FAILED`. The following remain open:

1. **Cart vs. diagram (BR-01).** The rules mention carts, but the requested model has no Cart. Confirm that carts are outside the V1 domain model or add them.
2. **Return/refund workflow (BR-10).** The workflow after shipment or delivery is mentioned but not modelled, and no entity or status represents it.
3. **"Eligible orders" (BR-10).** The eligibility criteria for cancellation are undefined. Which statuses qualify (`PENDING_PAYMENT`, `CONFIRMED`, `PROCESSING`) is an assumption until approved.
4. **Stock after cancelling a paid order.** Stock was already deducted from `physicalStock` at confirmation. No rule says whether it is restored on pre-shipment cancellation.
5. **Refund mechanics.** `REFUNDED` exists, but BR-10 only says "refunded when necessary". The refund trigger, actor and effect on order status are undefined.
6. **`UNKNOWN` payments.** Never produced by the V1 simulator. There is no rule for how it resolves, whether stock stays reserved, or whether the order can be cancelled.
7. **Multiple payments per order.** BR-07 cancels the order on failed payment, so retries seem impossible, yet the model allows 0..* payments. Clarify whether this is for duplicate requests, `UNKNOWN`, or future retries.
8. **Order status transitions.** Who or what moves orders to `PROCESSING`, `SHIPPED` and `DELIVERED` is not specified. Rules mention these states only in BR-10.
9. **Payment amount.** Not stated whether `Payment.amount` must equal `Order.totalAmount`, or whether partial payments are allowed.
10. **Idempotency key scope.** Unclear whether it is unique globally, per order or per customer, and who generates it.
11. **`adjustPhysicalStock(quantity)`.** Unclear whether the argument is a delta or an absolute value. BR-11 also says admins can *create* inventory, which no method covers explicitly.
12. **Navigability.** Specified associations are one-directional (for example, Order has no explicit link back to Customer). Implementation will likely need the foreign key on the many side.
13. **Derived attributes.** `Order.totalAmount` and `OrderItem.subtotal` are stored but derivable. Confirm they are intentionally persisted for historical integrity.
14. **Payment simulator placement.** `Payment.process()` sits on the entity, while the simulator is a service concern. Confirm that the entity method only applies a result.
15. **Product deactivation.** Whether deactivating a product affects open orders or existing reservations is undefined.
