-- Banking database schema (Phase 3)
-- Run this first, then data.sql

DROP DATABASE IF EXISTS bank;
CREATE DATABASE bank;
USE bank;

CREATE TABLE BRANCH (
    Branch_ID    INT AUTO_INCREMENT PRIMARY KEY,
    Branch_name  VARCHAR(50)  NOT NULL,
    Address      VARCHAR(100) NOT NULL,
    Phone        CHAR(10)
);

CREATE TABLE CUSTOMER (
    Customer_ID    INT AUTO_INCREMENT PRIMARY KEY,
    F_name         VARCHAR(30) NOT NULL,
    L_name         VARCHAR(30) NOT NULL,
    Street         VARCHAR(50) NOT NULL,
    City           VARCHAR(30) NOT NULL,
    State          CHAR(2)     NOT NULL,
    Zip            CHAR(5)     NOT NULL,
    Email          VARCHAR(50) UNIQUE,
    Date_of_birth  DATE        NOT NULL
);

CREATE TABLE CUSTOMER_PHONE (
    Customer_ID  INT      NOT NULL,
    Phone        CHAR(10) NOT NULL,
    PRIMARY KEY (Customer_ID, Phone),
    FOREIGN KEY (Customer_ID) REFERENCES CUSTOMER(Customer_ID) ON DELETE CASCADE
);

CREATE TABLE ACCOUNT (
    Account_no       INT AUTO_INCREMENT PRIMARY KEY,
    Account_type     VARCHAR(10)   NOT NULL,
    Balance          DECIMAL(12,2) NOT NULL DEFAULT 0,
    Status           VARCHAR(10)   NOT NULL DEFAULT 'Open',
    Opened_date      DATE          NOT NULL,
    Overdraft_limit  DECIMAL(10,2) NOT NULL DEFAULT 0,
    Interest_rate    DECIMAL(5,4)  NOT NULL DEFAULT 0,
    Branch_ID        INT           NOT NULL,
    FOREIGN KEY (Branch_ID) REFERENCES BRANCH(Branch_ID),
    CHECK (Account_type IN ('Checking', 'Savings')),
    CHECK (Status IN ('Open', 'Frozen', 'Closed')),
    CHECK (Overdraft_limit >= 0),
    CHECK (Interest_rate >= 0),
    CHECK (Balance >= -Overdraft_limit)
) AUTO_INCREMENT = 1001;

CREATE TABLE OWNS (
    Customer_ID  INT NOT NULL,
    Account_no   INT NOT NULL,
    PRIMARY KEY (Customer_ID, Account_no),
    FOREIGN KEY (Customer_ID) REFERENCES CUSTOMER(Customer_ID),
    FOREIGN KEY (Account_no)  REFERENCES ACCOUNT(Account_no)
);

-- TRANSACTION and Timestamp are SQL keywords, so they are quoted with backticks
CREATE TABLE `TRANSACTION` (
    Account_no   INT           NOT NULL,
    Txn_no       INT           NOT NULL,
    Txn_type     VARCHAR(10)   NOT NULL,
    Amount       DECIMAL(12,2) NOT NULL,
    `Timestamp`  DATETIME      NOT NULL,
    Description  VARCHAR(100),
    PRIMARY KEY (Account_no, Txn_no),
    FOREIGN KEY (Account_no) REFERENCES ACCOUNT(Account_no) ON DELETE CASCADE,
    CHECK (Txn_type IN ('Debit', 'Credit')),
    CHECK (Amount > 0)
);

CREATE TABLE CARD (
    Card_no     CHAR(16)    PRIMARY KEY,
    Card_type   VARCHAR(10) NOT NULL,
    Exp_date    DATE        NOT NULL,
    Status      VARCHAR(10) NOT NULL,
    Account_no  INT         NOT NULL,
    FOREIGN KEY (Account_no) REFERENCES ACCOUNT(Account_no),
    CHECK (Card_type IN ('Debit', 'Credit')),
    CHECK (Status IN ('Active', 'Blocked'))
);

CREATE TABLE TRANSFER (
    Transfer_ID   INT AUTO_INCREMENT PRIMARY KEY,
    Amount        DECIMAL(12,2) NOT NULL,
    Trans_date    DATETIME      NOT NULL,
    Status        VARCHAR(10)   NOT NULL,
    From_account  INT           NOT NULL,
    To_account    INT           NOT NULL,
    FOREIGN KEY (From_account) REFERENCES ACCOUNT(Account_no),
    FOREIGN KEY (To_account)   REFERENCES ACCOUNT(Account_no),
    CHECK (Amount > 0),
    CHECK (Status IN ('Completed', 'Failed')),
    CHECK (From_account <> To_account)
);

CREATE TABLE EMPLOYEE (
    Employee_ID  INT AUTO_INCREMENT PRIMARY KEY,
    F_name       VARCHAR(30)   NOT NULL,
    L_name       VARCHAR(30)   NOT NULL,
    Role         VARCHAR(20)   NOT NULL,
    Salary       DECIMAL(10,2) NOT NULL,
    Hire_date    DATE          NOT NULL,
    Branch_ID    INT           NOT NULL,
    FOREIGN KEY (Branch_ID) REFERENCES BRANCH(Branch_ID),
    CHECK (Salary > 0)
);

CREATE TABLE LOAN (
    Loan_ID              INT AUTO_INCREMENT PRIMARY KEY,
    Principal            DECIMAL(12,2) NOT NULL,
    Interest_rate        DECIMAL(5,4)  NOT NULL,
    Term_months          INT           NOT NULL,
    Start_date           DATE          NOT NULL,
    Status               VARCHAR(10)   NOT NULL,
    Outstanding_balance  DECIMAL(12,2) NOT NULL,
    Customer_ID          INT           NOT NULL,
    Approved_by          INT,
    FOREIGN KEY (Customer_ID) REFERENCES CUSTOMER(Customer_ID),
    FOREIGN KEY (Approved_by) REFERENCES EMPLOYEE(Employee_ID) ON DELETE SET NULL,
    CHECK (Principal > 0),
    CHECK (Interest_rate >= 0),
    CHECK (Term_months > 0),
    CHECK (Status IN ('Pending', 'Active', 'Paid')),
    CHECK (Outstanding_balance >= 0)
);
