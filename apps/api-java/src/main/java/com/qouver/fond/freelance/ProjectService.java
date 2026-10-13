package com.qouver.fond.freelance;

import com.qouver.fond.common.ApiException;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.util.List;

/**
 * Logika bisnis project. Satu-satunya lapisan @Transactional untuk modul ini.
 */
@ApplicationScoped
public class ProjectService {

    @Inject
    ProjectRepository repository;

    @Inject
    ClientRepository clientRepository;

    public List<Project> list(Long clientId) {
        return clientId == null ? repository.findAll() : repository.findByClient(clientId);
    }

    public Project get(long id) {
        return repository.findById(id).orElseThrow(() -> ApiException.notFound("project tidak ditemukan"));
    }

    @Transactional
    public Project create(ProjectInput in) {
        requireClient(in.clientId());
        long id = repository.create(
                in.clientId(),
                in.name(),
                in.status(),
                in.price(),
                in.hours(),
                in.currency(),
                in.startedAt(),
                in.endedAt());
        return get(id);
    }

    @Transactional
    public Project update(long id, ProjectInput in) {
        requireClient(in.clientId());
        if (!repository.update(
                id,
                in.clientId(),
                in.name(),
                in.status(),
                in.price(),
                in.hours(),
                in.currency(),
                in.startedAt(),
                in.endedAt())) {
            throw ApiException.notFound("project tidak ditemukan");
        }
        return get(id);
    }

    @Transactional
    public void delete(long id) {
        try {
            if (!repository.delete(id)) {
                throw ApiException.notFound("project tidak ditemukan");
            }
        } catch (org.jooq.exception.IntegrityConstraintViolationException e) {
            // Jaring pengaman: masih ada referensi FK ke project ini.
            throw ApiException.conflict("project tidak bisa dihapus (masih direferensikan)");
        }
    }

    private void requireClient(Long clientId) {
        if (clientId == null || clientRepository.findById(clientId).isEmpty()) {
            throw ApiException.badRequest("klien tidak ditemukan");
        }
    }
}
