# OrderFlow — Business Rules

**Version:** 1.0  
**Project:** Order Processing System

## BR-01 — Customer authentication
Only authenticated users can place orders, manage their carts or access their order history.

## BR-02 — Product availability
A customer can only order products that are active and have sufficient available inventory.

## BR-03 — Multiple products
An order can contain one or multiple products. Each product must have a strictly positive quantity.

## BR-04 — Stock reservation
When an order is created, the system must reserve the required inventory before processing payment.

## BR-05 — Inventory consistency
The system must prevent available inventory from becoming negative, even when multiple customers order simultaneously.

## BR-06 — Successful payment
When payment succeeds, the order becomes CONFIRMED and the reserved inventory becomes permanently deducted from physical stock.

## BR-07 — Failed payment
When payment fails, the order becomes CANCELLED and all reserved inventory must be released immediately.

## BR-08 — Payment uniqueness
An order cannot be successfully paid more than once. Duplicate payment requests must not create duplicate charges.

## BR-09 — Historical pricing
Each order item must preserve the product's unit price at the moment the order is created.

## BR-10 — Order cancellation
Customers can request cancellation at any time. Before shipment, eligible orders can be cancelled and refunded when necessary. After shipment or delivery, cancellation is handled through a return/refund workflow.

## BR-11 — Inventory administration
Only administrators can create, modify or adjust product inventory.

## BR-12 — Inventory protection
Administrators cannot reduce physical stock below the quantity already reserved for pending orders.

## BR-13 — Order ownership
Customers can only access and manage their own orders. Administrators can access all orders.

## BR-14 — Payment simulation
V1 uses an internal payment simulator that can return SUCCESS or FAILED without processing real financial transactions.

## BR-15 — Order total
The order total is calculated using the unit prices stored in order items multiplied by their respective quantities.

## BR-16 — Atomic order creation
Creating an order and reserving all required inventory must be handled consistently. If one product cannot be reserved, the entire reservation must be rolled back.
