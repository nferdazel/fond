package com.qouver.fond.freelance;

import com.qouver.fond.common.ApiException;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;

import java.util.List;

/**
 * Logika bisnis catatan waktu. Satu-satunya lapisan @Transactional modul ini.
 */
@ApplicationScoped
public class TimeEntryService {

    @Inject
    TimeEntryRepository repository;

    @Inject
    ProjectRepository projectRepository;

    public List<TimeEntry> list(Long projectId) {
        return repository.findAll(projectId);
    }

    /** Baris siap tagih untuk klien (billable, belum ditagih). */
    public List<TimeEntryRepository.BillableRow> billableByClient(long clientId) {
        return repository.findBillableByClient(clientId);
    }

    public TimeEntry get(long id) {
        return repository.findById(id)
                .orElseThrow(() -> ApiException.notFound("catatan waktu tidak ditemukan"));
    }

    @Transactional
    public TimeEntry create(TimeEntryInput in) {
        requireProject(in.projectId());
        long id = repository.create(in.projectId(), in.workDate(), in.minutes(),
                in.description(), billable(in));
        return get(id);
    }

    @Transactional
    public TimeEntry update(long id, TimeEntryInput in) {
        requireProject(in.projectId());
        if (!repository.update(id, in.projectId(), in.workDate(), in.minutes(),
                in.description(), billable(in))) {
            throw ApiException.notFound("catatan waktu tidak ditemukan");
        }
        return get(id);
    }

    @Transactional
    public void delete(long id) {
        if (repository.isLinkedToInvoice(id)) {
            throw ApiException.conflict("catatan waktu sudah ditagih; hapus invoice dulu");
        }
        if (!repository.delete(id)) {
            throw ApiException.notFound("catatan waktu tidak ditemukan");
        }
    }

    private static boolean billable(TimeEntryInput in) {
        return in.billable() == null || in.billable();
    }

    private void requireProject(Long projectId) {
        if (projectId == null || projectRepository.findById(projectId).isEmpty()) {
            throw ApiException.badRequest("project tidak ditemukan");
        }
    }
}
