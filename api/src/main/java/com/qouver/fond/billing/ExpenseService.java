package com.qouver.fond.billing;

import com.qouver.fond.common.ApiException;
import com.qouver.fond.freelance.ProjectRepository;
import com.qouver.fond.money.MoneyMath;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;

import java.math.BigDecimal;
import java.util.List;

/**
 * Logika bisnis pengeluaran. amount_idr dihitung server (kurs dibekukan).
 */
@ApplicationScoped
public class ExpenseService {

    @Inject
    ExpenseRepository repository;

    @Inject
    ProjectRepository projectRepository;

    public List<Expense> list(Long projectId) {
        return repository.findAll(projectId);
    }

    public Expense get(long id) {
        return repository.findById(id)
                .orElseThrow(() -> ApiException.notFound("pengeluaran tidak ditemukan"));
    }

    @Transactional
    public Expense create(ExpenseInput in) {
        requireProject(in.projectId());
        String currency = in.currency() == null ? "IDR" : in.currency();
        BigDecimal rate = (in.exchangeRate() == null || in.exchangeRate().signum() <= 0)
                ? BigDecimal.ONE : in.exchangeRate();
        BigDecimal amountIdr = MoneyMath.toIdr(in.amount(), rate);

        long id = repository.create(in.projectId(), in.incurredAt(), in.description(),
                in.amount(), currency, rate, amountIdr);
        return get(id);
    }

    @Transactional
    public Expense update(long id, ExpenseInput in) {
        requireProject(in.projectId());
        String currency = in.currency() == null ? "IDR" : in.currency();
        BigDecimal rate = (in.exchangeRate() == null || in.exchangeRate().signum() <= 0)
                ? BigDecimal.ONE : in.exchangeRate();
        BigDecimal amountIdr = MoneyMath.toIdr(in.amount(), rate);

        if (!repository.update(id, in.projectId(), in.incurredAt(), in.description(),
                in.amount(), currency, rate, amountIdr)) {
            throw ApiException.notFound("pengeluaran tidak ditemukan");
        }
        return get(id);
    }

    @Transactional
    public void delete(long id) {
        if (!repository.delete(id)) {
            throw ApiException.notFound("pengeluaran tidak ditemukan");
        }
    }

    private void requireProject(Long projectId) {
        if (projectId != null && projectRepository.findById(projectId).isEmpty()) {
            throw ApiException.badRequest("project tidak ditemukan");
        }
    }
}
